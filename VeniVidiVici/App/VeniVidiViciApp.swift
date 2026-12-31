import AppKit
import SwiftUI

/// What lives for as long as the app runs, with or without a window.
@MainActor
final class AppModel {
    static let shared = AppModel()

    let settings = AppSettings()
    let store = AgentStore()
    let navigation = Navigation()
    private let notifier = ReplyNotifier()
    /// Opens a main window. Given by the first window, and still good after it closes.
    var openMainWindow: (() -> Void)?
    private var observers: [NSObjectProtocol] = []

    private init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            // The folder may have been moved or plugged in while the app was in the background.
            MainActor.assumeIsolated {
                self?.settings.refreshVault()
                self?.settings.refreshLoginItem()
                self?.refreshLooking()
            }
        })
        // In the background or with the window put away, an answer is one nobody saw: it is marked and announced.
        let away: [NSNotification.Name] = [
            NSApplication.didResignActiveNotification, NSApplication.didHideNotification, NSApplication.didUnhideNotification,
            NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification,
        ]
        for name in away {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshLooking() }
            })
        }
        observers.append(center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] note in
            let closed = (note.object as? NSWindow).map(ObjectIdentifier.init)
            MainActor.assumeIsolated {
                // With the last window closed nothing is on screen: replies count as unread.
                guard let closing = NSApp.windows.first(where: { ObjectIdentifier($0) == closed }), AppModel.isMain(closing),
                      !NSApp.windows.contains(where: { $0 !== closing && $0.isVisible && AppModel.isMain($0) }) else { return }
                self?.store.visibleAgentID = nil
                self?.store.watch([])
            }
        })
        observers.append(center.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.store.stopAll() }
        })
        // While the tests run inside the app, nobody's real routine should start.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        notifier.start()
        notifier.open = { [weak self] agentID, conversationID in
            guard let self, self.store.agent(agentID) != nil else { return }
            self.store.selectConversation(conversationID, agentID: agentID)
            self.navigation.selectedAgentID = agentID
            self.showWindow()
        }
        store.onReplyOffScreen = { [weak self] agentID, conversationID in
            self?.announce(agentID, conversationID)
        }
        GlobalShortcut.action = { [weak self] in self?.showWindow() }
        if settings.globalShortcut { GlobalShortcut.set(enabled: true) }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "previewReopen") { previewReopen() }
        #endif
        Task { [weak self] in
            // Looks every half minute for daily routines whose time has come, window or no window.
            try? await Task.sleep(for: .seconds(5))
            while !Task.isCancelled {
                self?.runRoutines()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    /// Tells the store whether anyone can be looking at the window.
    private func refreshLooking() {
        store.isLooking = NSApp.isActive && !NSApp.isHidden
            && NSApp.windows.contains { AppModel.isMain($0) && $0.isVisible && !$0.isMiniaturized }
    }

    private static func isMain(_ window: NSWindow) -> Bool {
        window.identifier?.rawValue.hasPrefix(MenuBarSquad.windowID) == true
    }

    /// Brings the app to the front, opening a window when there is none.
    func showWindow(activating: Bool = true) {
        // A hidden app's window says it is not visible: without this a second one would open.
        if NSApp.isHidden { NSApp.unhide(nil) }
        if activating { NSApp.activate(ignoringOtherApps: true) }
        if let window = NSApp.windows.first(where: { AppModel.isMain($0) && ($0.isVisible || $0.isMiniaturized) }) {
            if window.isMiniaturized { window.deminiaturize(nil) }
            if activating { window.makeKeyAndOrderFront(nil) }
        } else {
            openMainWindow?()
        }
    }

    /// Posts a notification for a reply nobody is looking at.
    private func announce(_ agentID: UUID, _ conversationID: UUID) {
        guard settings.notifications, !NSApp.isActive, let agent = store.agent(agentID),
              let reply = store.conversation(conversationID, agentID: agentID)?
                  .messages.last(where: { $0.role == .agent && !$0.text.isEmpty }) else { return }
        notifier.post(agentID: agentID, conversationID: conversationID, title: agent.name, reply: reply.text)
    }

    #if DEBUG
    /// `-previewReopen YES` closes the window, asks for it back and writes what happened next to the data folder.
    private func previewReopen() {
        Task {
            try? await Task.sleep(for: .seconds(6))
            let open: @MainActor () -> Int = { NSApp.windows.filter { AppModel.isMain($0) && $0.isVisible }.count }
            let before = open()
            NSApp.windows.filter(AppModel.isMain).forEach { $0.close() }
            try? await Task.sleep(for: .seconds(2))
            let closed = open()
            let watching = store.visibleAgentID != nil
            showWindow(activating: false)
            try? await Task.sleep(for: .seconds(3))
            let shortcut = GlobalShortcut.set(enabled: true)
            GlobalShortcut.set(enabled: settings.globalShortcut)
            let report = "before=\(before) closed=\(closed) watchingAfterClose=\(watching) reopened=\(open()) shortcut=\(shortcut)\n"
            try? Data(report.utf8).write(to: AgentStore.supportFolder.appendingPathComponent("reopen.txt"))
        }
    }
    #endif

    /// Starts the daily routines whose time has come.
    func runRoutines() {
        // Not before the Second Brain folder was looked for: a routine without its notes would still count as done.
        guard settings.vaultChecked else { return }
        Task {
            // With the window closed nothing else looks: the folder may have come or gone since.
            await settings.checkVault()
            let prefix = settings.t("Routine", "Rotina")
            let locale = settings.language.locale
            store.runDueRoutines(config: settings.engineConfig, waitingForVault: settings.vaultMissing) { date in
                prefix + " · " + date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale))
            }
        }
    }
}

@main
struct VeniVidiViciApp: App {
    @StateObject private var settings = AppModel.shared.settings
    @StateObject private var store = AppModel.shared.store
    @StateObject private var navigation = AppModel.shared.navigation

    init() {
        // A closed pipe to an engine must be an error to handle, not a reason to quit.
        signal(SIGPIPE, SIG_IGN)
    }

    var body: some Scene {
        WindowGroup(id: MenuBarSquad.windowID) {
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
                Button(settings.t("New Agent", "Novo Agent")) {
                    // With the window closed there would be nowhere to show it.
                    AppModel.shared.showWindow()
                    navigation.startNewAgent()
                }
                .keyboardShortcut("n")
                .disabled(navigation.showingSplash || navigation.hasSheet)
            }
            CommandGroup(after: .newItem) {
                Button(settings.t("New Conversation", "Nova Conversa")) {
                    if let id = navigation.selectedAgentID { store.startNewConversation(id) }
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(navigation.showingSplash || navigation.selectedAgentID == nil)
            }
            CommandMenu(settings.t("Squad", "Esquadrão")) {
                Button(settings.t("The Squad", "O Esquadrão")) { navigation.showSquad() }
                    .keyboardShortcut("0")
                    .disabled(navigation.showingSplash)
                Button(settings.t("Round Table", "Mesa Redonda")) { navigation.showRoundTable() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                    .disabled(navigation.showingSplash)
                Button(settings.t("Search Conversations…", "Procurar nas Conversas…")) {
                    AppModel.shared.showWindow()
                    navigation.showingSearch = true
                }
                .keyboardShortcut("f")
                .disabled(navigation.showingSplash || navigation.hasSheet)
                Divider()
                ForEach(Array(store.agents.prefix(9).enumerated()), id: \.element.id) { index, agent in
                    Button(agent.name) { navigation.selectedAgentID = agent.id }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
                        .disabled(navigation.showingSplash)
                }
            }
            CommandGroup(replacing: .appSettings) {
                Button(settings.t("Settings…", "Definições…")) {
                    AppModel.shared.showWindow()
                    navigation.showingSettings = true
                }
                .keyboardShortcut(",")
                .disabled(navigation.showingSplash || navigation.hasSheet)
            }
            CommandGroup(replacing: .help) {
                if Sandbox.on {
                    Link(settings.t("VeniVidiVici Website", "Site do VeniVidiVici"), destination: Credits.site)
                } else {
                    Link(settings.t("VeniVidiVici on GitHub", "VeniVidiVici no GitHub"), destination: UpdateCheck.project)
                }
            }
        }

        // The system writes the same value back; publishing it again would redraw everything without end.
        MenuBarExtra(isInserted: Binding(
            get: { settings.menuBarIcon },
            set: { if $0 != settings.menuBarIcon { settings.menuBarIcon = $0 } }
        )) {
            MenuBarSquad()
                .environmentObject(settings)
                .environmentObject(store)
                .environmentObject(navigation)
        } label: {
            // The number of agents with an answer waiting sits next to the icon.
            Image(systemName: "square.grid.2x2.fill")
                .accessibilityLabel("VeniVidiVici")
            if !store.unread.isEmpty { Text("\(store.unread.count)") }
        }
    }
}

/// The squad in the menu bar: who is working, who has an answer waiting, and a way back to the window.
struct MenuBarSquad: View {
    static let windowID = "main"

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: AgentStore
    @EnvironmentObject private var navigation: Navigation

    var body: some View {
        ForEach(store.agents) { agent in
            Button(title(for: agent)) { show(agent.id) }
        }
        if !store.agents.isEmpty { Divider() }
        Button(settings.t("Open VeniVidiVici", "Abrir o VeniVidiVici")) { show(navigation.selectedAgentID) }
        Divider()
        Button(settings.t("Quit", "Sair")) { NSApp.terminate(nil) }
    }

    private func title(for agent: Agent) -> String {
        if store.isRunning(agent.id) { return agent.name + " · " + settings.t("working", "a trabalhar") }
        if store.unread.contains(agent.id) { return agent.name + " · " + settings.t("new reply", "resposta nova") }
        return agent.name
    }

    private func show(_ agentID: UUID?) {
        navigation.selectedAgentID = agentID
        AppModel.shared.showWindow()
    }
}

/// One question asked to several agents at once.
struct Round: Equatable {
    var question: String
    /// The agents asked, in order, each with the conversation its answer goes into.
    var seats: [Seat]
    /// The agent asked to compare the answers, once there is one.
    var summary: Seat?

    /// What the agent comparing the answers is asked.
    static func summaryRequest(question: String, answers: [(name: String, text: String)], portuguese: Bool) -> String {
        let opening = portuguese
            ? "Fiz esta pergunta a vários agents:"
            : "I asked several agents this question:"
        let closing = portuguese
            ? "Compara as respostas: diz em que concordam, em que diferem e o que recomendas. Sê breve."
            : "Compare the answers: say where they agree, where they differ and what you recommend. Be brief."
        let body = answers.map { "## \($0.name)\n\n\($0.text)" }.joined(separator: "\n\n")
        return "\(opening)\n\n> \(question.replacingOccurrences(of: "\n", with: "\n> "))\n\n\(body)\n\n\(closing)"
    }

    struct Seat: Equatable, Identifiable {
        var agentID: UUID
        var conversationID: UUID
        var id: UUID { conversationID }
    }
}

/// An answer of one agent passed on to another, as a file attached to the next message.
struct Handover {
    var agentID: UUID
    var attachment: Attachment
}

/// Where the user is in the app.
@MainActor
final class Navigation: ObservableObject {
    @Published var showingSplash = true
    @Published var selectedAgentID: UUID?
    @Published var showingSettings = false
    /// The agent being created or edited, when the editor is open.
    @Published var editing: Agent?
    /// True while the round table is the screen behind the selected agent.
    @Published var showingRoundTable = false
    /// The last question asked at the round table, and who is answering it.
    @Published var round: Round?
    /// The agent waiting for the user to confirm its removal.
    @Published var deleting: Agent?
    @Published var showingSearch = false
    /// An answer on its way to another agent, until that agent's conversation opens.
    var handover: Handover?
    /// What was being written to each agent when its conversation was left.
    var drafts: [UUID: (text: String, attachments: [Attachment])] = [:]
    /// Who is invited to the round table.
    var invited: Set<UUID> = []

    /// True while a sheet is open over the window, or asked for.
    var hasSheet: Bool {
        showingSettings || showingSearch || editing != nil
    }

    func showSquad() {
        showingRoundTable = false
        selectedAgentID = nil
    }

    func showRoundTable() {
        showingRoundTable = true
        selectedAgentID = nil
    }

    func startNewAgent() {
        editing = Agent.blank()
    }

    /// Hands an answer of one agent to another: its conversation opens with the answer attached as a file.
    func pass(_ answer: String, from agent: Agent, to other: UUID) {
        handover = Handover(
            agentID: other,
            attachment: Attachment(
                name: BrainVault.slug(agent.name) + ".md",
                text: String(answer.prefix(Attachment.limit)),
                truncated: answer.count > Attachment.limit
            )
        )
        showingRoundTable = false
        selectedAgentID = other
    }
}

struct RootView: View {
    @EnvironmentObject private var navigation: Navigation
    @Environment(\.openWindow) private var openWindow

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
        // Kept for when no window is left to ask: a notification or the shortcut can still open one.
        .onAppear {
            let openWindow = openWindow
            AppModel.shared.openMainWindow = { openWindow(id: MenuBarSquad.windowID) }
        }
    }
}

#if DEBUG
/// Opens the app straight on one screen, for checking the interface while developing:
/// `-preview squad|editor|settings|chat|table|search`, optionally with `-previewAgent 2 -previewMessage "..."`,
/// `-previewPopover history|writes|rename|edit`, `-previewBottom YES`, `-previewActions YES`, `-previewAttach /file`,
/// `-previewHandover 1`, `-previewQuery "..."`, `-previewSeats 0,2`, `-previewSummary 1`, `-previewRestore YES`,
/// `-previewNoEngines YES`, `-previewReopen YES`, `-previewConnect /folder` to connect a Second Brain as the
/// panel would, `-previewSize 1440x900` for a window of that size, and `-dataFolder /path` to keep the real squad out of it.
@MainActor
enum Preview {
    static func apply(navigation: Navigation, store: AgentStore, settings: AppSettings) {
        let defaults = UserDefaults.standard
        if let folder = defaults.string(forKey: "previewConnect") {
            settings.connect(URL(fileURLWithPath: folder, isDirectory: true))
        }
        guard let screen = defaults.string(forKey: "preview") else { return }
        navigation.showingSplash = false
        Task {
            // Sheets need the window to be on screen first.
            try? await Task.sleep(for: .seconds(0.8))
            let size = (defaults.string(forKey: "previewSize") ?? "").split(separator: "x").compactMap { Double($0) }
            if size.count == 2, let window = NSApp.windows.first(where: \.canBecomeMain) {
                let top = window.screen.map { Double($0.visibleFrame.maxY) } ?? size[1]
                window.setFrame(NSRect(x: 0, y: top - size[1], width: size[0], height: size[1]), display: true)
            }
            open(screen, navigation: navigation, store: store, settings: settings)
        }
    }

    private static func open(_ screen: String, navigation: Navigation, store: AgentStore, settings: AppSettings) {
        let defaults = UserDefaults.standard
        switch screen {
        case "editor":
            let index = defaults.integer(forKey: "previewAgent")
            navigation.editing = (store.agents.indices.contains(index) ? store.agents[index] : store.agents.first)
                ?? AgentTemplate.all[0].makeAgent(language: settings.language, existingFolders: [])
        case "settings":
            navigation.showingSettings = true
        case "table":
            navigation.showingRoundTable = true
        case "search":
            navigation.showingSearch = true
        case "chat":
            let index = defaults.integer(forKey: "previewAgent")
            guard store.agents.indices.contains(index) else { break }
            let id = store.agents[index].id
            navigation.selectedAgentID = id
            if let message = defaults.string(forKey: "previewMessage") {
                let files = defaults.string(forKey: "previewAttach")
                    .flatMap { Attachment.load(URL(fileURLWithPath: $0)) }
                    .map { [$0] } ?? []
                store.send(message, attachments: files, to: id, config: settings.engineConfig)
            }
        default:
            break
        }
    }
}
#endif
