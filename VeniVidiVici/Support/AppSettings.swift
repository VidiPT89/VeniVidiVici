import AppKit
import SwiftUI

enum AppLanguage: String, CaseIterable, Identifiable {
    case en, pt
    var id: String { rawValue }

    var label: String {
        switch self {
        case .en: return "English"
        case .pt: return "Português (Portugal)"
        }
    }

    var locale: Locale {
        Locale(identifier: self == .pt ? "pt_PT" : "en_US")
    }
}

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
}

/// User preferences. Everything here is persisted in UserDefaults.
@MainActor
final class AppSettings: ObservableObject {
    private let defaults: UserDefaults

    @Published var language: AppLanguage {
        didSet { defaults.set(language.rawValue, forKey: Keys.language) }
    }

    @Published var appearance: AppAppearance {
        didSet {
            defaults.set(appearance.rawValue, forKey: Keys.appearance)
            applyAppearance()
        }
    }

    /// Folder of the Second Brain (an Obsidian-style vault of Markdown notes).
    @Published var vaultPath: String {
        didSet { defaults.set(vaultPath, forKey: Keys.vaultPath) }
    }

    /// Optional override for the Claude Code executable. Empty means "find it".
    @Published var claudePath: String {
        didSet { defaults.set(claudePath, forKey: Keys.claudePath) }
    }

    @Published var ollamaURL: String {
        didSet { defaults.set(ollamaURL, forKey: Keys.ollamaURL) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        language = AppLanguage(rawValue: defaults.string(forKey: Keys.language) ?? "") ?? .en
        appearance = AppAppearance(rawValue: defaults.string(forKey: Keys.appearance) ?? "") ?? .system
        vaultPath = defaults.string(forKey: Keys.vaultPath) ?? AppSettings.guessVaultPath()
        claudePath = defaults.string(forKey: Keys.claudePath) ?? ""
        ollamaURL = defaults.string(forKey: Keys.ollamaURL) ?? "http://localhost:11434"
    }

    /// Picks the text for the current language.
    func t(_ english: String, _ portuguese: String) -> String {
        language == .pt ? portuguese : english
    }

    func applyAppearance() {
        guard let app = NSApp else { return }
        switch appearance {
        case .system: app.appearance = nil
        case .light: app.appearance = NSAppearance(named: .aqua)
        case .dark: app.appearance = NSAppearance(named: .darkAqua)
        }
    }

    var vaultExists: Bool {
        var isDirectory: ObjCBool = false
        return !vaultPath.isEmpty
            && FileManager.default.fileExists(atPath: vaultPath, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }

    var engineConfig: EngineConfig {
        EngineConfig(
            vaultPath: vaultExists ? vaultPath : nil,
            claudePath: ClaudeEngine.locateExecutable(override: claudePath),
            ollamaURL: ollamaURL,
            language: language
        )
    }

    private static func guessVaultPath() -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let candidates = ["Desktop/SecondBrain", "Documents/SecondBrain", "SecondBrain"]
        for candidate in candidates {
            let url = home.appendingPathComponent(candidate)
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
                return url.path
            }
        }
        return ""
    }

    private enum Keys {
        static let language = "language"
        static let appearance = "appearance"
        static let vaultPath = "vaultPath"
        static let claudePath = "claudePath"
        static let ollamaURL = "ollamaURL"
    }
}

enum Credits {
    static let developer = "David Arsénio Martins"
    static let site = URL(string: "https://ividi.dev/")!
    static let siteLabel = "ividi.dev"
    static let github = URL(string: "https://github.com/VidiPT89/")!
    static let githubLabel = "github.com/VidiPT89"
}
