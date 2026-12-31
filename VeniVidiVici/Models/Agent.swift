import Foundation

enum Species: String, Codable, CaseIterable, Identifiable {
    case blob, robot, ghost, cat, alien, mushroom, wizard, frog, octopus, bear, penguin, bunny
    var id: String { rawValue }
}

enum EngineKind: String, Codable, CaseIterable, Identifiable {
    case claude, ollama
    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claude: return "Claude Code"
        case .ollama: return "Ollama"
        }
    }

    /// The engines this copy of the app can use: in the sandbox it cannot run Claude Code.
    static var available: [EngineKind] { Sandbox.on ? [.ollama] : allCases }
    /// The engine a new agent starts with.
    static var preferred: EngineKind { Sandbox.on ? .ollama : .claude }
}

enum BrainAccess: String, Codable, CaseIterable, Identifiable {
    case none, read, readWrite
    var id: String { rawValue }
}

struct Agent: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var role: String
    var instructions: String
    var species: Species
    /// Body colour, 0...1 on the colour wheel.
    var hue: Double
    /// Colour of the details (antenna, hat, nose).
    var accentHue: Double
    var engine: EngineKind
    /// Empty means "the engine's default model".
    var model: String
    var brainAccess: BrainAccess
    /// Top-level vault folders this agent concentrates on. Empty means the whole vault.
    var folders: [String]
    var createdAt = Date()
    /// Something the agent does by itself once a day, when set.
    var routine: Routine?

    static func blank() -> Agent {
        let hue = Double.random(in: 0...1)
        return Agent(
            name: "",
            role: "",
            instructions: "",
            species: Species.allCases.randomElement() ?? .blob,
            hue: hue,
            accentHue: (hue + Double.random(in: 0.3...0.6)).truncatingRemainder(dividingBy: 1),
            engine: .preferred,
            model: "",
            brainAccess: .read,
            folders: []
        )
    }

    /// True when a change between two versions alters what the engine is told,
    /// which means a running engine session can no longer be continued.
    func changesBriefing(comparedTo other: Agent) -> Bool {
        name != other.name || role != other.role || instructions != other.instructions
            || engine != other.engine || model != other.model
            || brainAccess != other.brainAccess || folders != other.folders
    }
}

/// A message the agent sends itself once a day, on the days chosen, while the app is open.
struct Routine: Codable, Equatable {
    var enabled = false
    var hour = 9
    var minute = 0
    var prompt = ""
    var lastRun: Date?
    /// The days it runs on, as calendar weekdays (1 is Sunday). Nil means every day.
    var weekdays: [Int]?

    /// True when the routine runs on the day of `date`.
    func runs(on date: Date, calendar: Calendar = .current) -> Bool {
        guard let weekdays, !weekdays.isEmpty else { return true }
        return weekdays.contains(calendar.component(.weekday, from: date))
    }

    var isReady: Bool {
        enabled && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Due when today is one of its days, the time has passed and it has not run today yet.
    func isDue(now: Date, calendar: Calendar = .current) -> Bool {
        guard isReady, runs(on: now, calendar: calendar),
              let scheduled = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now),
              now >= scheduled else { return false }
        if let lastRun, calendar.isDate(lastRun, inSameDayAs: now) { return false }
        return true
    }
}

struct ChatMessage: Identifiable, Codable, Equatable {
    enum Role: String, Codable { case user, agent, error }

    var id = UUID()
    var role: Role
    var text: String
    var date = Date()
    /// Vault-relative path when the message was saved to the brain.
    var savedPath: String?
    /// Notes the agent read or was handed for this reply, vault-relative.
    var sources: [String]?
    /// Notes the agent created or changed in this reply, vault-relative.
    var written: [String]?
    /// Where the earlier version of each changed note was kept: vault-relative path to the copy.
    var previous: [String: String]?
    /// Names of the files the user attached to this message.
    var attachments: [String]?
    /// The content of those files, as it was handed to the engine.
    var attachmentText: String?
    /// Pictures attached to this message: names of the files kept in the app's own folder.
    var images: [String]?

    /// What the engine receives: the attached files followed by the message.
    var fullText: String {
        guard let attachmentText, !attachmentText.isEmpty else { return text }
        return attachmentText + "\n\n" + text
    }
}

struct Conversation: Identifiable, Codable, Equatable {
    var id = UUID()
    var title = ""
    var createdAt = Date()
    var updatedAt = Date()
    var messages: [ChatMessage] = []
    /// Engine session to continue, when the engine keeps one.
    var sessionID: String?

    init() {}

    /// Files written by earlier versions only have messages and a session.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        messages = try values.decodeIfPresent([ChatMessage].self, forKey: .messages) ?? []
        sessionID = try values.decodeIfPresent(String.self, forKey: .sessionID)
        id = try values.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        let firstDate = messages.first?.date ?? Date()
        createdAt = try values.decodeIfPresent(Date.self, forKey: .createdAt) ?? firstDate
        updatedAt = try values.decodeIfPresent(Date.self, forKey: .updatedAt) ?? messages.last?.date ?? firstDate
        title = try values.decodeIfPresent(String.self, forKey: .title)
            ?? Conversation.title(from: messages.first { $0.role == .user }?.text ?? "")
    }

    /// What came back for the first question, before the conversation went on.
    var firstAnswer: [ChatMessage] {
        Array(messages.dropFirst().prefix { $0.role != .user })
    }

    /// The whole conversation as Markdown, to paste somewhere else.
    func markdown(agentName: String, ownerName: String) -> String {
        var parts: [String] = title.isEmpty ? [] : ["# " + title]
        for message in messages where message.role != .error && !message.text.isEmpty {
            let name = message.role == .user ? ownerName : agentName
            parts.append("**\(name):**\n\n\(message.text)")
        }
        return parts.joined(separator: "\n\n")
    }

    static func title(from text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.count > 60 ? String(trimmed.prefix(58)) + "…" : trimmed
    }
}

/// A file written to a vault by an agent, for the activity list.
struct BrainWrite: Identifiable, Equatable {
    var id: String { path + date.description }
    let path: String
    let date: Date
    /// The copy of the note as it was before, when it already existed.
    var previous: String?
}
