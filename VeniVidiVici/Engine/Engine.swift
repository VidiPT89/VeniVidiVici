import Foundation

struct EngineConfig {
    /// Nil when no Second Brain folder is set or it does not exist.
    var vaultPath: String?
    /// Nil when Claude Code is not installed.
    var claudePath: String?
    var ollamaURL: String
    var language: AppLanguage
}

enum EngineEvent: Equatable {
    /// A piece of the reply, to append to what is already shown.
    case text(String)
    /// The agent used a tool, for example reading a note.
    case tool(name: String, detail: String)
    /// Notes handed to the agent as context.
    case sources([String])
    /// The engine session, to continue the conversation later.
    case session(String)
}

enum EngineError: LocalizedError, Equatable {
    case claudeMissing
    case ollamaUnreachable(String)
    case ollamaNoModel
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .claudeMissing: return "Claude Code was not found on this Mac."
        case .ollamaUnreachable(let url): return "Ollama is not answering at \(url)."
        case .ollamaNoModel: return "No Ollama model is selected."
        case .failed(let message): return message
        }
    }
}

struct EngineRequest {
    var agent: Agent
    var userText: String
    /// Earlier messages of the conversation, oldest first.
    var history: [ChatMessage]
    var sessionID: String?
    var config: EngineConfig
}

enum AgentRunner {
    static func run(_ request: EngineRequest) -> AsyncThrowingStream<EngineEvent, Error> {
        switch request.agent.engine {
        case .claude: return ClaudeEngine.run(request)
        case .ollama: return OllamaEngine.run(request)
        }
    }
}

enum PromptBuilder {
    /// The briefing that turns an engine into one specific agent.
    static func systemPrompt(for agent: Agent, config: EngineConfig, canUseTools: Bool) -> String {
        var parts: [String] = []
        let role = agent.role.isEmpty ? "a focused assistant" : agent.role
        parts.append("You are \(agent.name), a specialised agent. Your speciality: \(role).")
        if !agent.instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append("Instructions from your owner:\n\(agent.instructions)")
        }
        parts.append("""
        Stay within your speciality. If asked for something outside it, say so in one line and still help when it is simple.
        Reply in the language the owner writes in. When that is Portuguese, use European Portuguese (Portugal), informal "tu".
        Be direct and practical. Use Markdown for structure when it helps. Never use the em dash character.
        """)

        if agent.brainAccess != .none, let vault = config.vaultPath {
            var brain = "You are connected to the owner's Second Brain: a personal vault of Markdown notes at \(vault)."
            if !agent.folders.isEmpty {
                brain += " Concentrate on these folders: \(agent.folders.map { $0 + "/" }.joined(separator: ", "))."
            }
            if canUseTools {
                brain += " Your working directory is the vault. Search and read the relevant notes (Glob, Grep, Read) before answering anything that depends on the owner's context, and mention the notes you relied on by their path. Do not invent what the notes do not say."
                if agent.brainAccess == .readWrite {
                    brain += """
                     You may create and update notes. Follow the vault's own routing rules for where each note belongs, name dated files YYYY-MM-DD, and when in doubt put the note in inbox/. \
                    Never delete, move or rename a note, and add to existing notes instead of replacing their content. Never touch hidden folders (.brain, .obsidian, .claude, .git). \
                    Never send messages or contact anyone: you only write notes. Say which files you wrote.
                    """
                } else {
                    brain += " You have read access only: you cannot change the vault."
                }
            } else {
                brain += " The app gives you passages from the notes that match each question. Rely on them, mention the note paths you used, and say so when they do not cover the question. You cannot change the vault."
            }
            parts.append(brain)
            if let rules = BrainVault.constitution(vaultPath: vault) {
                parts.append("The vault's own rules and context about its owner follow. Respect them.\n<vault_rules>\n\(rules)\n</vault_rules>")
            }
        }
        return parts.joined(separator: "\n\n")
    }

    /// Folds earlier messages into the prompt for engines that are not continuing a session.
    static func transcript(_ history: [ChatMessage], limit: Int = 12) -> String {
        history
            .filter { $0.role != .error && !$0.text.isEmpty }
            .suffix(limit)
            .map { ($0.role == .user ? "Owner: " : "You: ") + $0.text }
            .joined(separator: "\n\n")
    }
}
