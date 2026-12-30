import Foundation

/// Runs an agent through the Claude Code command line installed on the Mac.
enum ClaudeEngine {
    static let models: [(id: String, label: String)] = [
        ("", "Default"),
        ("fable", "Fable"),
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

    /// Rules that keep agents away from the vault's machinery: hidden files and folders are off limits
    /// wherever they are, and scripts, configuration and the vault's own rules cannot be changed.
    /// With focus folders, the other folders of the vault are off limits too.
    static func protectionSettings(vaultPath: String, focus: [String] = []) -> String {
        let root = URL(fileURLWithPath: vaultPath).resolvingSymlinksInPath().path
        var hidden: Set<String> = [".brain", ".obsidian", ".claude", ".git"]
        var others: [String] = []
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []
        for entry in entries {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: root + "/" + entry, isDirectory: &isDirectory), isDirectory.boolValue else { continue }
            if entry.hasPrefix(".") {
                hidden.insert(entry)
            } else if !focus.isEmpty, !focus.contains(where: { $0.caseInsensitiveCompare(entry) == .orderedSame }) {
                others.append(entry)
            }
        }
        var deny: [String] = []
        for folder in others.sorted() {
            deny.append("Read(/\(root)/\(folder)/**)")
            deny.append("Edit(/\(root)/\(folder)/**)")
        }
        for folder in hidden.sorted() {
            deny.append("Read(/\(root)/\(folder)/**)")
            deny.append("Edit(/\(root)/\(folder)/**)")
        }
        // Hidden files at the root, such as .env, are as private as the hidden folders.
        deny.append("Read(/\(root)/.*)")
        deny.append("Edit(/\(root)/.*)")
        // And so are the hidden files and folders further in.
        for pattern in ["**/.*", "**/.*/**"] {
            deny.append("Read(/\(root)/\(pattern))")
            deny.append("Edit(/\(root)/\(pattern))")
        }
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
        ]
        // Pictures cannot travel as plain text: the message goes as one line of JSON instead.
        if !request.images.isEmpty {
            arguments += ["--input-format", "stream-json"]
        }
        arguments += [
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
            arguments += ["--settings", protectionSettings(vaultPath: vault, focus: agent.folders)]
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

    /// What is written to standard input: the text alone, or a JSON message carrying the pictures too.
    static func input(for request: EngineRequest) -> Data {
        let text = prompt(for: request)
        guard !request.images.isEmpty else { return Data(text.utf8) }
        var content: [[String: Any]] = request.images.map { picture in
            [
                "type": "image",
                "source": ["type": "base64", "media_type": "image/jpeg", "data": picture.base64EncodedString()],
            ]
        }
        content.append(["type": "text", "text": text])
        let message: [String: Any] = ["type": "user", "message": ["role": "user", "content": content]]
        let line = (try? JSONSerialization.data(withJSONObject: message)) ?? Data()
        return line + Data("\n".utf8)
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
                    // Told when the engine ends, instead of waiting on a thread: that wait could miss the end and never return.
                    let ended = AsyncStream<Void> { end in
                        process.terminationHandler = { _ in
                            end.yield()
                            end.finish()
                        }
                    }
                    try Task.checkCancellation()
                    try process.run()
                    running.add(process)
                    defer { running.remove(process) }
                    // Stopped while it was starting: nobody else is left to end it.
                    if Task.isCancelled { process.terminate() }
                    // Read as it comes, so a talkative failure cannot fill the pipe and stall the process.
                    let complaints = Task.detached { errors.fileHandleForReading.readDataToEndOfFile() }
                    try? input.fileHandleForWriting.write(contentsOf: ClaudeEngine.input(for: request))
                    try? input.fileHandleForWriting.close()

                    var parser = ClaudeStreamParser()
                    let backups = BrainBackup.newRunFolder()
                    /// Notes with no copy to keep, such as the ones this reply created: what they hold later is the agent's own.
                    var uncopied: Set<String> = []
                    for try await line in output.fileHandleForReading.bytes.lines {
                        for event in parser.parse(line: line) {
                            guard case .willWrite(let path) = event else {
                                continuation.yield(event)
                                continue
                            }
                            // Copied right here, before the engine gets to change the note.
                            guard !uncopied.contains(path) else { continue }
                            if let kept = BrainBackup.keep(path, vaultPath: request.config.vaultPath, in: backups) {
                                continuation.yield(.kept(path: kept.path, copy: kept.copy))
                            } else {
                                uncopied.insert(path)
                            }
                        }
                    }
                    for await _ in ended { break }
                    // Stopped: the engine may still be on its way out, and asking a live process how it ended would crash the app.
                    if Task.isCancelled || process.isRunning { throw CancellationError() }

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

    /// Stops every engine still working, so none is left behind when the app quits.
    static func terminateAll() {
        running.terminateAll()
    }

    private static let running = RunningProcesses()

    private final class RunningProcesses: @unchecked Sendable {
        private let lock = NSLock()
        private var processes: [Process] = []

        func add(_ process: Process) {
            lock.withLock { processes.append(process) }
        }

        func remove(_ process: Process) {
            lock.withLock { processes.removeAll { $0 === process } }
        }

        func terminateAll() {
            let all = lock.withLock { processes }
            for process in all where process.isRunning { process.terminate() }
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
    /// Notes being read, by tool call, until the answer says whether they were handed over.
    private var pendingReads: [String: String] = [:]
    /// Write calls still arriving piece by piece: position in the reply, call and what came so far.
    private var arrivingWrites: [Int: (id: String, input: String)] = [:]
    /// Write calls whose file was already announced.
    private var announced: Set<String> = []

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
            if eventType == "content_block_start",
               let index = event["index"] as? Int,
               let block = event["content_block"] as? [String: Any],
               block["type"] as? String == "tool_use",
               let name = block["name"] as? String, name == "Write" || name == "Edit",
               let id = block["id"] as? String {
                arrivingWrites[index] = (id, "")
                return []
            }
            if eventType == "content_block_delta",
               let index = event["index"] as? Int,
               var arriving = arrivingWrites[index],
               let delta = event["delta"] as? [String: Any],
               delta["type"] as? String == "input_json_delta",
               let piece = delta["partial_json"] as? String {
                arriving.input += piece
                // The file is named before its new content, so it is known while the content is still arriving.
                if let path = Self.filePath(inPartial: arriving.input) {
                    arrivingWrites[index] = nil
                    return announced.insert(arriving.id).inserted ? [.willWrite(path)] : []
                }
                arrivingWrites[index] = arriving
                return []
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
                    if name == "Write" || name == "Edit", let id = block["id"] as? String, !detail.isEmpty {
                        pendingWrites[id] = detail
                        if announced.insert(id).inserted { events.append(.willWrite(detail)) }
                    }
                    if name == "Read", let id = block["id"] as? String, !detail.isEmpty { pendingReads[id] = detail }
                    events.append(.tool(name: name, detail: detail))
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
                guard let id = block["tool_use_id"] as? String else { continue }
                let failed = block["is_error"] as? Bool == true
                if let path = pendingReads.removeValue(forKey: id), failed { events.append(.refused(path)) }
                if let path = pendingWrites.removeValue(forKey: id), !failed { events.append(.wrote(path)) }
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

    /// The `file_path` of a tool call whose JSON input has not fully arrived yet.
    static func filePath(inPartial input: String) -> String? {
        guard let key = input.range(of: "\"file_path\""),
              let colon = input[key.upperBound...].firstIndex(of: ":"),
              let open = input[input.index(after: colon)...].firstIndex(of: "\"") else { return nil }
        var index = input.index(after: open)
        var escaped = false
        while index < input.endIndex {
            let character = input[index]
            if escaped {
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "\"" {
                // Read as JSON, so escaped characters come out right.
                let literal = String(input[open...index])
                return (try? JSONSerialization.jsonObject(with: Data(literal.utf8), options: .fragmentsAllowed)) as? String
            }
            index = input.index(after: index)
        }
        return nil
    }
}
