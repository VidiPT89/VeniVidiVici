import AppKit
import ServiceManagement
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

enum AppAppearance: String, Identifiable {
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
    /// A folder the owner picks goes through `connect`, so the sandboxed app keeps its way in.
    @Published var vaultPath: String {
        didSet {
            defaults.set(vaultPath, forKey: Keys.vaultPath)
            if vaultPath != passPath { release() }
            if !vaultPath.isEmpty, withoutNotes { withoutNotes = false }
            refreshVault()
        }
    }

    /// The folder the sandboxed app was let into, for as long as it is the Second Brain, and the path its pass is for.
    private var granted: URL?
    private var passPath: String?

    /// Makes a folder the owner chose in a panel the Second Brain. In the sandbox the way in is kept
    /// for the next time the app opens.
    func connect(_ folder: URL) {
        if Sandbox.on {
            release()
            defaults.set(Sandbox.pass(to: folder), forKey: Keys.vaultPass)
            passPath = folder.path
            if folder.startAccessingSecurityScopedResource() { granted = folder }
        }
        vaultPath = folder.path
    }

    private func release() {
        granted?.stopAccessingSecurityScopedResource()
        granted = nil
        passPath = nil
        defaults.removeObject(forKey: Keys.vaultPass)
    }

    /// The folder the sandboxed app was let into last time, opened again. Nil when there was none or it is gone.
    private static func reopen(_ defaults: UserDefaults) -> (folder: URL, open: Bool)? {
        guard let pass = defaults.data(forKey: Keys.vaultPass), let found = Sandbox.folder(for: pass) else { return nil }
        if let renewed = found.renewed { defaults.set(renewed, forKey: Keys.vaultPass) }
        return (found.url, found.url.startAccessingSecurityScopedResource())
    }

    /// The owner chose to use the agents with no Second Brain at all, so nothing keeps asking for one.
    @Published var withoutNotes: Bool {
        didSet { defaults.set(withoutNotes, forKey: Keys.withoutNotes) }
    }

    /// True once the app knows there is no folder to work in and the owner has not said that is fine.
    var asksForBrain: Bool { vaultChecked && !vaultExists && !withoutNotes }

    /// Whether the Second Brain folder is there. Looked up away from the main thread,
    /// because a protected folder can make the answer wait on a macOS privacy prompt.
    @Published private(set) var vaultExists = false
    /// False until the first look at the folder has an answer.
    @Published private(set) var vaultChecked = false

    /// Optional override for the Claude Code executable. Empty means "find it".
    @Published var claudePath: String {
        didSet { defaults.set(claudePath, forKey: Keys.claudePath) }
    }

    @Published var ollamaURL: String {
        didSet { defaults.set(ollamaURL, forKey: Keys.ollamaURL) }
    }

    /// The Ollama model that finds notes by meaning. Empty lets the app choose among the installed ones.
    @Published var embeddingModel: String {
        didSet { defaults.set(embeddingModel, forKey: Keys.embeddingModel) }
    }

    /// Shows the squad in the menu bar, so it stays at hand with the window closed.
    @Published var menuBarIcon: Bool {
        didSet { defaults.set(menuBarIcon, forKey: Keys.menuBarIcon) }
    }

    /// Posts a macOS notification when an agent answers while the app is not in front.
    @Published private(set) var notifications: Bool {
        didSet { defaults.set(notifications, forKey: Keys.notifications) }
    }
    /// Set when macOS said the app may not post notifications.
    @Published private(set) var notificationsDenied = false

    /// Turns notifications on, after asking macOS, or off.
    func setNotifications(_ wanted: Bool) {
        guard wanted else {
            notifications = false
            notificationsDenied = false
            return
        }
        Task {
            let allowed = await ReplyNotifier.askPermission()
            notifications = allowed
            notificationsDenied = !allowed
        }
    }

    /// Brings the app to the front from anywhere with a keyboard shortcut.
    @Published var globalShortcut: Bool {
        didSet { defaults.set(globalShortcut, forKey: Keys.globalShortcut) }
    }

    /// True when macOS opens the app as the user logs in. macOS keeps this, not the app.
    @Published private(set) var opensAtLogin = SMAppService.mainApp.status == .enabled
    /// Set when macOS refused the last change.
    @Published private(set) var loginItemFailed = false

    /// Asks macOS to open the app at login, or to stop doing so.
    func setOpensAtLogin(_ wanted: Bool) {
        // It may have been changed in System Settings since the app last looked.
        if (SMAppService.mainApp.status == .enabled) != wanted {
            if wanted {
                try? SMAppService.mainApp.register()
            } else {
                try? SMAppService.mainApp.unregister()
            }
        }
        refreshLoginItem()
        // Refused, or waiting for approval in System Settings.
        loginItemFailed = opensAtLogin != wanted
    }

    /// Reads from macOS whether the app opens at login.
    func refreshLoginItem() {
        let enabled = SMAppService.mainApp.status == .enabled
        if enabled != opensAtLogin { opensAtLogin = enabled }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        language = AppLanguage(rawValue: defaults.string(forKey: Keys.language) ?? "") ?? .en
        appearance = AppAppearance(rawValue: defaults.string(forKey: Keys.appearance) ?? "") ?? .system
        let saved = defaults.string(forKey: Keys.vaultPath) ?? ""
        if !Sandbox.on {
            vaultPath = saved
        } else if let last = AppSettings.reopen(defaults) {
            // Only a folder the owner handed over can be read: the path alone opens nothing.
            granted = last.open ? last.folder : nil
            passPath = last.folder.path
            vaultPath = last.folder.path
            // The folder may have been moved or renamed since: the path shown follows it.
            if last.folder.path != saved { defaults.set(last.folder.path, forKey: Keys.vaultPath) }
        } else if defaults.data(forKey: Keys.vaultPass) != nil {
            // The folder is away, as on a disk that is not plugged in: it stays chosen and is looked for again.
            passPath = saved
            vaultPath = saved
        } else {
            vaultPath = ""
        }
        withoutNotes = defaults.bool(forKey: Keys.withoutNotes)
        notifications = defaults.bool(forKey: Keys.notifications)
        globalShortcut = defaults.bool(forKey: Keys.globalShortcut)
        claudePath = defaults.string(forKey: Keys.claudePath) ?? ""
        ollamaURL = defaults.string(forKey: Keys.ollamaURL) ?? "http://localhost:11434"
        embeddingModel = defaults.string(forKey: Keys.embeddingModel) ?? ""
        menuBarIcon = defaults.object(forKey: Keys.menuBarIcon) as? Bool ?? true
        refreshVault(guessing: !Sandbox.on && defaults.string(forKey: Keys.vaultPath) == nil)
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

    /// Looks again for the Second Brain folder. `guessing` tries the usual places when none was chosen yet.
    func refreshVault(guessing: Bool = false) {
        let path = vaultPath
        Task {
            if guessing, path.isEmpty {
                let guess = await Task.detached { AppSettings.guessVaultPath() }.value
                if vaultPath.isEmpty, !guess.isEmpty {
                    vaultPath = guess
                } else if !vaultChecked {
                    vaultChecked = true
                }
                return
            }
            await checkVault()
        }
    }

    /// Looks for the chosen folder now, off the main thread.
    func checkVault() async {
        if Sandbox.on, granted == nil, !vaultPath.isEmpty, let back = AppSettings.reopen(defaults) {
            // The folder that was away is back, perhaps under another path.
            if back.open { granted = back.folder }
            if back.folder.path != vaultPath {
                passPath = back.folder.path
                vaultPath = back.folder.path
                return
            }
        }
        let path = vaultPath
        let found = await Task.detached { AppSettings.isFolder(path) }.value
        guard path == vaultPath else { return }
        if found != vaultExists { vaultExists = found }
        if !vaultChecked { vaultChecked = true }
    }

    /// True when a folder was chosen but is not there, as with a disk that is not plugged in yet.
    var vaultMissing: Bool { !vaultPath.isEmpty && !vaultExists }

    nonisolated static func isFolder(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return !path.isEmpty
            && FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }

    var engineConfig: EngineConfig {
        EngineConfig(
            vaultPath: vaultExists ? vaultPath : nil,
            claudePath: Sandbox.on ? nil : ClaudeEngine.locateExecutable(override: claudePath),
            ollamaURL: ollamaURL,
            embeddingModel: embeddingModel,
            language: language
        )
    }

    private nonisolated static func guessVaultPath() -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return ["Desktop/SecondBrain", "Documents/SecondBrain", "SecondBrain"]
            .map { home.appendingPathComponent($0).path }
            .first(where: isFolder) ?? ""
    }

    private enum Keys {
        static let language = "language"
        static let appearance = "appearance"
        static let vaultPath = "vaultPath"
        static let vaultPass = "vaultPass"
        static let claudePath = "claudePath"
        static let ollamaURL = "ollamaURL"
        static let embeddingModel = "embeddingModel"
        static let menuBarIcon = "menuBarIcon"
        static let withoutNotes = "withoutNotes"
        static let notifications = "notifications"
        static let globalShortcut = "globalShortcut"
    }
}

enum Credits {
    static let developer = "David Arsénio Martins"
    static let site = URL(string: "https://ividi.dev/")!
    static let siteLabel = "ividi.dev"
    static let github = URL(string: "https://github.com/VidiPT89/")!
    static let githubLabel = "github.com/VidiPT89"
}
