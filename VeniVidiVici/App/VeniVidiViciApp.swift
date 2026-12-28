import SwiftUI

@main
struct VeniVidiViciApp: App {
    @StateObject private var settings = AppSettings()
    @StateObject private var store = AgentStore()
    @StateObject private var navigation = Navigation()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(store)
                .environmentObject(navigation)
                .environment(\.locale, settings.language.locale)
                .frame(minWidth: 980, minHeight: 640)
                .onAppear {
                    settings.applyAppearance()
                    #if DEBUG
                    Preview.apply(navigation: navigation, store: store, settings: settings)
                    #endif
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1200, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(settings.t("New Agent", "Novo Agent")) { navigation.startNewAgent() }
                    .keyboardShortcut("n")
                    .disabled(navigation.showingSplash)
            }
            CommandGroup(replacing: .appSettings) {
                Button(settings.t("Settings…", "Definições…")) { navigation.showingSettings = true }
                    .keyboardShortcut(",")
                    .disabled(navigation.showingSplash)
            }
        }
    }
}

/// Where the user is in the app.
@MainActor
final class Navigation: ObservableObject {
    @Published var showingSplash = true
    @Published var selectedAgentID: UUID?
    @Published var showingSettings = false
    /// The agent being created or edited, when the editor is open.
    @Published var editing: Agent?
    /// The agent waiting for the user to confirm its removal.
    @Published var deleting: Agent?

    func startNewAgent() {
        editing = Agent.blank()
    }
}

struct RootView: View {
    @EnvironmentObject private var navigation: Navigation

    var body: some View {
        ZStack {
            if navigation.showingSplash {
                SplashView {
                    withAnimation(.easeInOut(duration: 0.55)) { navigation.showingSplash = false }
                }
                .transition(.opacity.combined(with: .scale(scale: 1.06)))
                .zIndex(1)
            } else {
                MainView()
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
        }
        .background(Theme.background)
        .tint(Theme.accent)
    }
}

#if DEBUG
/// Opens the app straight on one screen, for checking the interface while developing:
/// `-preview squad|editor|settings|chat`, optionally with `-previewAgent 2 -previewMessage "..."`
/// and `-dataFolder /path` to keep the real squad out of it.
@MainActor
enum Preview {
    static func apply(navigation: Navigation, store: AgentStore, settings: AppSettings) {
        let defaults = UserDefaults.standard
        guard let screen = defaults.string(forKey: "preview") else { return }
        navigation.showingSplash = false
        Task {
            // Sheets need the window to be on screen first.
            try? await Task.sleep(for: .seconds(0.8))
            open(screen, navigation: navigation, store: store, settings: settings)
        }
    }

    private static func open(_ screen: String, navigation: Navigation, store: AgentStore, settings: AppSettings) {
        let defaults = UserDefaults.standard
        switch screen {
        case "editor":
            navigation.editing = store.agents.first
                ?? AgentTemplate.all[0].makeAgent(language: settings.language, existingFolders: [])
        case "settings":
            navigation.showingSettings = true
        case "chat":
            let index = defaults.integer(forKey: "previewAgent")
            guard store.agents.indices.contains(index) else { break }
            let id = store.agents[index].id
            navigation.selectedAgentID = id
            if let message = defaults.string(forKey: "previewMessage") {
                store.send(message, to: id, config: settings.engineConfig)
            }
        default:
            break
        }
    }
}
#endif
