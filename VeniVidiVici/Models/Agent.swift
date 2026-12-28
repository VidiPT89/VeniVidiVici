import Foundation

enum Species: String, Codable, CaseIterable, Identifiable {
    case blob, robot, ghost, cat, alien, mushroom, wizard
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

    static func blank() -> Agent {
        let hue = Double.random(in: 0...1)
        return Agent(
            name: "",
            role: "",
            instructions: "",
            species: Species.allCases.randomElement() ?? .blob,
            hue: hue,
            accentHue: (hue + Double.random(in: 0.3...0.6)).truncatingRemainder(dividingBy: 1),
            engine: .claude,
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

struct ChatMessage: Identifiable, Codable, Equatable {
    enum Role: String, Codable { case user, agent, error }

    var id = UUID()
    var role: Role
    var text: String
    var date = Date()
    /// Vault-relative path when the message was saved to the brain.
    var savedPath: String?
}

struct Conversation: Codable, Equatable {
    var messages: [ChatMessage] = []
    /// Engine session to continue, when the engine keeps one.
    var sessionID: String?
}
