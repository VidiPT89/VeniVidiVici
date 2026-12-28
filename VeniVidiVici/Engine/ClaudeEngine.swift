import Foundation

/// Runs an agent through the Claude Code command line installed on the Mac.
enum ClaudeEngine {
    static let models: [(id: String, label: String)] = [
        ("", "Default"),
        ("sonnet", "Sonnet"),
        ("opus", "Opus"),
        ("haiku", "Haiku"),
    ]

    static func locateExecutable(override: String = "") -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            override,
            "\(home)/.local/bin/claude",
            "\(home)/.claude/local/claude",
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude",
        ]
        return candidates.first { !$0.isEmpty && FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Tools the agent may use, by brain access. Nothing here can run commands or reach the network.
    static func tools(for agent: Agent, hasVault: Bool) -> [String] {
        guard hasVault else { return [] }
        switch agent.brainAccess {
        case .none: return []
        case .read: return ["Read", "Glob", "Grep"]
        case .readWrite: return ["Read", "Glob", "Grep", "Write", "Edit"]
        }
    }

    /// Rules that keep agents away from the vault's machinery: hidden folders are off limits,
    /// and scripts, configuration and the vault's own rules cannot be changed.
    static func protectionSettings(vaultPath: String) -> String {
        let root = URL(fileURLWithPath: vaultPath).resolvingSymlinksInPath().path
        var hidden: Set<String> = [".brain", ".obsidian", ".claude", ".git"]
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []
        for entry in entries where entry.hasPrefix(".") {
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: root + "/" + entry, isDirectory: &isDirectory), isDirectory.boolValue {
                hidden.insert(entry)
            }
        }
        var deny: [String] = []
        for folder in hidden.sorted() {
            deny.append("Read(/\(root)/\(folder)/**)")
            deny.append("Edit(/\(root)/\(folder)/**)")
        }
        // Hidden files at the root, such as .env, are as private as the hidden folders.
        deny.append("Read(/\(root)/.*)")
        deny.append("Edit(/\(root)/.*)")
        for name in ["CLAUDE.md", "AGENTS.md"] {
            deny.append("Edit(/\(root)/\(name))")
        }
        for kind in protectedExtensions {
            deny.append("Edit(/\(root)/**/*.\(kind))")
        }
        for name in ["Makefile", "Dockerfile", "Rakefile", "Justfile"] {
            deny.append("Edit(/\(root)/**/\(name))")
        }
        let settings = ["permissions": ["deny": deny]]
        let data = (try? JSONSerialization.data(withJSONObject: settings, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data()
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    /// Files of these kinds can run or configure something, so agents may read them but never change them.
    static let protectedExtensions = [
        "sh", "bash", "zsh", "fish", "command", "tool", "py", "js", "mjs", "cjs", "ts", "rb", "pl", "php", "lua",
        "applescript", "scpt", "swift", "go", "json", "yml", "yaml", "toml", "plist", "ini", "cfg", "conf", "env",
    ]

    static func arguments(for request: EngineRequest, newSessionID: String) -> [String] {
        let agent = request.agent
        let tools = tools(for: agent, hasVault: request.config.vaultPath != nil)
        var arguments = [
            "-p",
            "--output-format", "stream-json",
            "--verbose",
            "--include-partial-messages",
            "--restricted",
            "--strict-mcp-config",
            "--disable-slash-commands",
            "--permission-prompts", "none",
            "--system-prompt", PromptBuilder.systemPrompt(for: agent, config: request.config, canUseTools: !tools.isEmpty),
            "--tools", tools.joined(separator: ","),
        ]
        if !tools.isEmpty {
            arguments += ["--allowedTools", tools.joined(separator: ",")]
        }
        if !tools.isEmpty, let vault = request.config.vaultPath {
            arguments += ["--settings", protectionSettings(vaultPath: vault)]
        }
        if tools.contains("Write") {
            arguments += ["--permission-mode", "acceptEdits"]
        }
        if !agent.model.isEmpty {
            arguments += ["--model", agent.model]
        }
        if let sessionID = request.sessionID {
            arguments += ["--resume", sessionID]
        } else {
            arguments += ["--session-id", newSessionID]
        }
        return arguments
    }

    /// The text sent on standard input.
    static func prompt(for request: EngineRequest) -> String {
        guard request.sessionID == nil else { return request.userText }
        let earlier = PromptBuilder.transcript(request.history)
        guard !earlier.isEmpty else { return request.userText }
        return "Our conversation so far:\n\n\(earlier)\n\nOwner's new message:\n\(request.userText)"
    }

    static func run(_ request: EngineRequest) -> AsyncThrowingStream<EngineEvent, Error> {
        AsyncThrowingStream { continuation in
            guard let executable = request.config.claudePath else {
                continuation.finish(throwing: EngineError.claudeMissing)
                return
            }
            let process = Process()
            let task = Task.detached {
                do {
                    // Reading the vault can wait on a macOS privacy prompt, so it stays off the main thread.
                    process.executableURL = URL(fileURLWithPath: executable)
                    process.arguments = arguments(for: request, newSessionID: UUID().uuidString.lowercased())
                    process.currentDirectoryURL = workingDirectory(for: request)
                    process.environment = environment()
                    let input = Pipe()
                    let output = Pipe()
                    let errors = Pipe()
                    process.standardInput = input
                    process.standardOutput = output
                    process.standardError = errors
                    try Task.checkCancellation()
                    try process.run()
                    // Read as it comes, so a talkative failure cannot fill the pipe and stall the process.
                    let complaints = Task.detached { errors.fileHandleForReading.readDataToEndOfFile() }
                    if let data = prompt(for: request).data(using: .utf8) {
                        try? input.fileHandleForWriting.write(contentsOf: data)
                    }
                    try? input.fileHandleForWriting.close()

                    var parser = ClaudeStreamParser()
                    for try await line in output.fileHandleForReading.bytes.lines {
                        for event in parser.parse(line: line) {
                            continuation.yield(event)
                        }
                    }
                    process.waitUntilExit()

                    if let failure = parser.failure {
                        throw failure.isEmpty ? EngineError.unfinished : EngineError.failed(failure)
                    }
                    if process.terminationStatus != 0, !parser.finished, !Task.isCancelled {
                        let message = String(data: await complaints.value, encoding: .utf8)?
                            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        throw message.isEmpty ? EngineError.stopped : EngineError.failed(String(message.suffix(600)))
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
                if process.isRunning { process.terminate() }
            }
        }
    }

    private static func workingDirectory(for request: EngineRequest) -> URL {
        if request.agent.brainAccess != .none, let vault = request.config.vaultPath {
            return URL(fileURLWithPath: vault)
        }
        // Agents without brain access work in an empty folder of their own.
        let folder = AgentStore.supportFolder.appendingPathComponent("workspace", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static func environment() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        for key in ["CLAUDECODE", "CLAUDE_CODE_ENTRYPOINT", "CLAUDE_CODE_SSE_PORT"] {
            environment.removeValue(forKey: key)
        }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let extra = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"]
        let current = environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        environment["PATH"] = (extra + [current]).joined(separator: ":")
        return environment
    }
}

/// Turns the command line's stream of JSON lines into events.
struct ClaudeStreamParser {
    private(set) var finished = false
    private(set) var failure: String?
    private var receivedText = false
    private var partialsSeen = false
    /// Notes the agent asked to write, by tool call, until the vault answers.
    private var pendingWrites: [String: String] = [:]

    mutating func parse(line: String) -> [EngineEvent] {
        guard let data = line.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = object["type"] as? String else { return [] }

        switch type {
        case "system":
            if object["subtype"] as? String == "init", let session = object["session_id"] as? String {
                return [.session(session)]
            }
            return []

        case "stream_event":
            guard let event = object["event"] as? [String: Any],
                  let eventType = event["type"] as? String else { return [] }
            partialsSeen = true
            if eventType == "content_block_start",
               let block = event["content_block"] as? [String: Any],
               block["type"] as? String == "text" {
                // A new paragraph after the agent paused to use a tool.
                return receivedText ? [.text("\n\n")] : []
            }
            if eventType == "content_block_delta",
               let delta = event["delta"] as? [String: Any],
               delta["type"] as? String == "text_delta",
               let text = delta["text"] as? String, !text.isEmpty {
                receivedText = true
                return [.text(text)]
            }
            return []

        case "assistant":
            guard let message = object["message"] as? [String: Any],
                  let content = message["content"] as? [[String: Any]] else { return [] }
            var events: [EngineEvent] = []
            for block in content {
                switch block["type"] as? String {
                case "tool_use":
                    let name = block["name"] as? String ?? ""
                    let input = block["input"] as? [String: Any] ?? [:]
                    let detail = (input["file_path"] as? String)
                        ?? (input["pattern"] as? String)
                        ?? (input["path"] as? String)
                        ?? ""
                    events.append(.tool(name: name, detail: detail))
                    if name == "Write" || name == "Edit", let id = block["id"] as? String, !detail.isEmpty {
                        pendingWrites[id] = detail
                    }
                case "text":
                    // Only used when partial messages did not arrive.
                    if !partialsSeen, let text = block["text"] as? String, !text.isEmpty {
                        events.append(.text(receivedText ? "\n\n" + text : text))
                        receivedText = true
                    }
                default:
                    break
                }
            }
            return events

        case "user":
            // The answers to tool calls: a write only counts once it was accepted.
            guard let message = object["message"] as? [String: Any],
                  let content = message["content"] as? [[String: Any]] else { return [] }
            var events: [EngineEvent] = []
            for block in content where block["type"] as? String == "tool_result" {
                guard let id = block["tool_use_id"] as? String,
                      let path = pendingWrites.removeValue(forKey: id) else { continue }
                if block["is_error"] as? Bool != true {
                    events.append(.wrote(path))
                }
            }
            return events

        case "result":
            finished = true
            let text = object["result"] as? String ?? ""
            if object["is_error"] as? Bool == true {
                failure = text
                return []
            }
            if !receivedText, !text.isEmpty {
                receivedText = true
                return [.text(text)]
            }
            return []

        default:
            return []
        }
    }
}
