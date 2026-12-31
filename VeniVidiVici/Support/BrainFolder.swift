import AppKit

/// The panels that connect the app to a Second Brain folder.
@MainActor
enum BrainFolder {
    /// Asks for a folder that already exists.
    static func choose(settings: AppSettings) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = settings.t("Choose", "Escolher")
        if !settings.vaultPath.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: settings.vaultPath)
        }
        if panel.runModal() == .OK, let url = panel.url {
            settings.connect(url)
        }
    }

    /// Asks where to put a new Second Brain, creates it and connects it. Returns false when creating failed.
    @discardableResult
    static func create(settings: AppSettings) -> Bool {
        let panel = NSSavePanel()
        panel.title = settings.t("Create a Second Brain", "Criar um Segundo Cérebro")
        panel.nameFieldStringValue = "SecondBrain"
        panel.prompt = settings.t("Create", "Criar")
        panel.canCreateDirectories = true
        // In the sandbox "Documents" is a folder hidden inside the app's own container: the panel chooses the place.
        if !Sandbox.on {
            panel.directoryURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        }
        guard panel.runModal() == .OK, let url = panel.url else { return true }
        do {
            try BrainStarter.create(at: url, portuguese: settings.language == .pt)
        } catch {
            return false
        }
        settings.connect(url)
        NSWorkspace.shared.activateFileViewerSelecting([url])
        return true
    }
}
