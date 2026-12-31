import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Saves agents to files and brings them back, to share or keep a copy.
@MainActor
enum AgentFiles {
    static func export(_ agent: Agent, store: AgentStore, settings: AppSettings) {
        guard let data = store.exportData(for: agent) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = BrainVault.slug(agent.name) + ".agent.json"
        panel.prompt = settings.t("Export", "Exportar")
        if panel.runModal() == .OK, let url = panel.url {
            try? data.write(to: url, options: .atomic)
        }
    }

    /// Returns how many agents were added, or nil when the user cancelled.
    /// How many agents were added, and the names of those that asked to change notes and came in reading only.
    /// Nil when nothing was chosen.
    static func importAgents(store: AgentStore, settings: AppSettings) -> (added: Int, lowered: [String])? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = settings.t("Import", "Importar")
        guard panel.runModal() == .OK else { return nil }
        var added = 0
        var lowered: [String] = []
        for url in panel.urls {
            if let data = try? Data(contentsOf: url), let imported = store.importAgent(from: data) {
                added += 1
                if imported.lowered { lowered.append(imported.agent.name) }
            }
        }
        return (added, lowered)
    }
}

/// What can be done to an agent from a right click.
struct AgentMenu: View {
    let agent: Agent
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: AgentStore
    @EnvironmentObject private var navigation: Navigation

    var body: some View {
        Button(settings.t("Edit", "Editar")) { navigation.editing = agent }
        Button(settings.t("Duplicate", "Duplicar")) {
            store.duplicate(agent, suffix: settings.t("copy", "cópia"))
        }
        Button(settings.t("Export…", "Exportar…")) {
            AgentFiles.export(agent, store: store, settings: settings)
        }
        Divider()
        Button(settings.t("Move up", "Mover para cima")) { store.move(agent.id, by: -1) }
            .disabled(!store.canMove(agent.id, by: -1))
        Button(settings.t("Move down", "Mover para baixo")) { store.move(agent.id, by: 1) }
            .disabled(!store.canMove(agent.id, by: 1))
        Divider()
        Button(settings.t("Delete", "Apagar"), role: .destructive) { navigation.deleting = agent }
    }
}
