import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// A conversation with one agent.
struct ChatView: View {
    let agent: Agent

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: AgentStore
    @EnvironmentObject private var navigation: Navigation
    @State private var draft = ""
    @State private var attachments: [Attachment] = []
    @State private var attachmentProblem = false
    @State private var dropTargeted = false
    @State private var showingHistory = false
    @State private var showingWrites = false
    @State private var pasteMonitor: Any?
    @State private var renaming: Conversation?
    @State private var newTitle = ""
    /// The last question is in the message field, being put in other words.
    @State private var editing = false
    /// What was in the message field before the question took its place.
    @State private var setAside: (draft: String, attachments: [Attachment])?
    /// False once the reader scrolls up while an answer arrives, so it is not pulled back down.
    @State private var followsEnd = true
    @State private var scrollMonitor: Any?
    @FocusState private var composerFocused: Bool

    private var conversation: Conversation { store.conversation(for: agent.id) }
    private var messages: [ChatMessage] { conversation.messages }
    /// The agent is busy, here or in another of its conversations.
    private var running: Bool { store.isRunning(agent.id) }
    private var runningHere: Bool { store.isRunningHere(agent.id) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Theme.border).frame(height: 1)

            if messages.isEmpty {
                welcome
            } else {
                transcript
                    .id(conversation.id)
            }

            composer
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    .background(Theme.accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(10)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in attach([url]) }
                }
            }
            return true
        }
        .alert(
            settings.t("Rename the conversation", "Mudar o nome da conversa"),
            isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }),
            presenting: renaming
        ) { chosen in
            TextField(settings.t("Name", "Nome"), text: $newTitle)
            Button(settings.t("Rename", "Mudar")) {
                store.renameConversation(chosen.id, agentID: agent.id, to: newTitle)
            }
            Button(settings.t("Cancel", "Cancelar"), role: .cancel) {}
        }
        .onChange(of: store.current[agent.id]) {
            // The question being edited belongs to the conversation that was left.
            if editing {
                editing = false
                draft = ""
                setAside = nil
            }
        }
        .onChange(of: store.canEditQuestion(agent.id)) { _, can in
            // The question was asked again some other way, or its answer wrote a note: what is typed next is a new message.
            if !can, editing {
                editing = false
                setAside = nil
            }
        }
        .onAppear {
            composerFocused = true
            // What was being written when this conversation was left comes back.
            if let kept = navigation.drafts.removeValue(forKey: agent.id), navigation.handover?.agentID != agent.id {
                draft = kept.text
                attachments = kept.attachments
            }
            takeHandover()
            watchPaste()
            watchScroll()
        }
        .onDisappear {
            if let pasteMonitor { NSEvent.removeMonitor(pasteMonitor) }
            pasteMonitor = nil
            if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
            scrollMonitor = nil
            // A question being edited is not a message in the making: what it replaced is.
            let text = editing ? setAside?.draft ?? "" : draft
            let files = editing ? setAside?.attachments ?? [] : attachments
            if store.agent(agent.id) != nil, !text.isEmpty || !files.isEmpty {
                navigation.drafts[agent.id] = (text, files)
            }
        }
        #if DEBUG
        .task {
            // Opens a popover straight away, for checking the interface while developing.
            guard let popover = UserDefaults.standard.string(forKey: "previewPopover") else { return }
            try? await Task.sleep(for: .seconds(0.7))
            showingHistory = popover == "history"
            showingWrites = popover == "writes"
            if popover == "rename" {
                let open = store.conversation(for: agent.id)
                newTitle = open.title
                renaming = open
            }
            if popover == "edit" { editQuestion() }
        }
        .task {
            // `-previewHandover 1` passes the last answer on to that agent, as the button under it does.
            let defaults = UserDefaults.standard
            guard let index = Int(defaults.string(forKey: "previewHandover") ?? ""), store.agents.indices.contains(index),
                  store.agents[index].id != agent.id,
                  let reply = messages.last(where: { $0.role == .agent }) else { return }
            try? await Task.sleep(for: .seconds(1.5))
            navigation.pass(reply.text, from: agent, to: store.agents[index].id)
        }
        #endif
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 14) {
            PixelAvatar(agent: agent, mood: store.mood(for: agent.id), size: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(agent.name)
                    .font(Theme.title(20))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    if !agent.role.isEmpty {
                        Text(agent.role)
                            .font(Theme.body(12.5))
                            .foregroundStyle(Theme.muted)
                            .lineLimit(1)
                    }
                    AgentBadges(agent: agent)
                        .fixedSize()
                }
            }
            Spacer(minLength: 10)

            Group {
                let writes = store.writes(for: agent.id)
                if !writes.isEmpty {
                    Button {
                        showingWrites = true
                    } label: {
                        Label("\(writes.count)", systemImage: "brain.fill")
                    }
                    .buttonStyle(SoftButtonStyle(tint: Theme.pink))
                    .help(settings.t("Notes this agent wrote in your brain", "Notas que este agent gravou no teu cérebro"))
                    .accessibilityLabel(settings.t("Notes written: \(writes.count)", "Notas gravadas: \(writes.count)"))
                    .popover(isPresented: $showingWrites, arrowEdge: .bottom) {
                        WritesList(writes: writes)
                    }
                }

                let history = store.history(for: agent.id)
                Button {
                    showingHistory = true
                } label: {
                    Label(settings.t("History", "Histórico"), systemImage: "clock.arrow.circlepath")
                }
                .buttonStyle(SoftButtonStyle())
                .disabled(history.isEmpty)
                .opacity(history.isEmpty ? 0.4 : 1)
                .popover(isPresented: $showingHistory, arrowEdge: .bottom) {
                    HistoryList(agent: agent, conversations: history, currentID: conversation.id) {
                        showingHistory = false
                    } rename: { chosen in
                        // Asked from the window, not from the popover, which would take the question with it when it closes.
                        showingHistory = false
                        newTitle = chosen.title
                        renaming = chosen
                    }
                }

                Button {
                    store.startNewConversation(agent.id)
                    composerFocused = true
                } label: {
                    Label(settings.t("New conversation", "Nova conversa"), systemImage: "plus.bubble.fill")
                }
                .buttonStyle(SoftButtonStyle())
                .disabled(messages.isEmpty)
                .opacity(messages.isEmpty ? 0.4 : 1)

                Button {
                    navigation.editing = agent
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .frame(height: 16)
                }
                .buttonStyle(SoftButtonStyle())
                .help(settings.t("Edit \(agent.name)", "Editar \(agent.name)"))
                .accessibilityLabel(settings.t("Edit \(agent.name)", "Editar \(agent.name)"))
            }
            .fixedSize()
        }
        .padding(.horizontal, 24)
        .padding(.top, 40)
        .padding(.bottom, 14)
        .background(Theme.background.opacity(0.82))
    }

    // MARK: Empty conversation

    private var welcome: some View {
        VStack(spacing: 16) {
            Spacer()
            ZStack(alignment: .bottom) {
                AgentStage(hue: agent.hue, height: 170)
                    .frame(width: 300)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                PixelAvatar(agent: agent, mood: runningHere ? store.mood(for: agent.id) : .idle, size: 128)
                    .padding(.bottom, 14)
            }
            Text(settings.t("\(agent.name) is ready", "\(agent.name) está a postos"))
                .font(Theme.title(22))
                .foregroundStyle(Theme.text)
            Text(agent.role.isEmpty
                ? settings.t("Write a message to get started.", "Escreve uma mensagem para começar.")
                : agent.role)
                .font(Theme.body(14))
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
            Text(settings.t("Drop a note, a PDF or a picture here to hand it over.", "Larga aqui uma nota, um PDF ou uma imagem para lha entregar."))
                .font(Theme.label(10.5))
                .foregroundStyle(Theme.muted.opacity(0.75))
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .transition(.opacity)
    }

    // MARK: Messages

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    // The reply being prepared has no text yet: the thinking row stands in for it.
                    ForEach(messages.filter { $0.role != .agent || !$0.text.isEmpty }) { message in
                        MessageRow(message: message, agent: agent, isLast: message.id == messages.last?.id, edit: editQuestion)
                            .transition(.asymmetric(
                                insertion: .move(edge: .bottom).combined(with: .opacity),
                                removal: .opacity
                            ))
                    }
                    if runningHere, let run = store.runs[agent.id], !run.hasText {
                        ThinkingRow(agent: agent, run: run)
                            .transition(.opacity)
                    }
                    Color.clear.frame(height: 1).id("end")
                        // Back at the end, the answer is followed again.
                        .onAppear { followsEnd = true }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
                .frame(maxWidth: 860, alignment: .leading)
                .frame(maxWidth: .infinity)
                .animation(.spring(response: 0.38, dampingFraction: 0.82), value: messages.count)
            }
            .onAppear { proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: messages.last?.text.count) {
                if followsEnd { proxy.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: messages.count) {
                followsEnd = true
                withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: store.runs[agent.id]) {
                if followsEnd { proxy.scrollTo("end", anchor: .bottom) }
            }
        }
    }

    // MARK: Composer

    private var canSend: Bool {
        !running && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if running, !runningHere {
                Label(
                    settings.t("\(agent.name) is busy in another conversation.", "\(agent.name) está a trabalhar noutra conversa."),
                    systemImage: "bolt.fill"
                )
                .font(Theme.body(12))
                .foregroundStyle(Theme.mint)
            }
            if rewording {
                HStack(spacing: 8) {
                    Label(
                        settings.t("Editing your last question. Its answer will be replaced; what was attached stays.", "A editar a tua última pergunta. A resposta vai ser trocada; os anexos mantêm-se."),
                        systemImage: "pencil"
                    )
                    .font(Theme.body(12))
                    .foregroundStyle(Theme.gold)
                    Button(settings.t("Cancel", "Cancelar"), action: stopEditing)
                    .buttonStyle(MiniButtonStyle())
                }
            }
            if !attachments.isEmpty || attachmentProblem {
                FlowLayout(spacing: 6) {
                    ForEach(attachments) { file in
                        AttachmentChip(name: file.name, truncated: file.truncated, isPicture: file.image != nil) {
                            attachments.removeAll { $0.id == file.id }
                            attachmentProblem = false
                        }
                    }
                    if attachmentProblem {
                        Text(settings.t("Only text files, PDFs and pictures can be attached, five at most.", "Só dá para anexar ficheiros de texto, PDF e imagens, no máximo cinco."))
                            .font(Theme.body(11.5))
                            .foregroundStyle(Theme.gold)
                            .padding(.vertical, 4)
                    }
                }
            }
            HStack(alignment: .bottom, spacing: 10) {
                Button(action: chooseFiles) {
                    Image(systemName: "paperclip")
                        .font(.system(size: 15, weight: .bold))
                        .frame(width: 20, height: 22)
                }
                .buttonStyle(SoftButtonStyle())
                .help(settings.t("Attach notes, PDFs or pictures. A copied screenshot can be pasted.", "Anexar notas, PDF ou imagens. Uma captura de ecrã copiada pode ser colada."))
                .accessibilityLabel(settings.t("Attach files", "Anexar ficheiros"))
                .padding(.bottom, 3)
                // What was attached to the question stays with it.
                .disabled(rewording)

                TextField(
                    settings.t("Message \(agent.name)…", "Mensagem para \(agent.name)…"),
                    text: $draft,
                    axis: .vertical
                )
                .textFieldStyle(.plain)
                .font(Theme.body(14.5))
                .lineLimit(1...8)
                .focused($composerFocused)
                .onSubmit(send)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .card(cornerRadius: 12)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Theme.accent.opacity(composerFocused ? 0.7 : 0), lineWidth: 1.5)
                )
                .animation(.easeOut(duration: 0.15), value: composerFocused)

                if running {
                    Button {
                        store.stop(agent.id)
                    } label: {
                        Label(settings.t("Stop", "Parar"), systemImage: "stop.fill")
                    }
                    .buttonStyle(PixelButtonStyle(color: Theme.danger))
                } else {
                    Button(action: send) {
                        Label(settings.t("Send", "Enviar"), systemImage: "paperplane.fill")
                    }
                    .buttonStyle(PixelButtonStyle())
                    .disabled(!canSend)
                    .opacity(canSend ? 1 : 0.45)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 18)
        .frame(maxWidth: 908)
        .frame(maxWidth: .infinity)
        .background(Theme.background.opacity(0.82))
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: running)
        .animation(.easeOut(duration: 0.15), value: attachments)
    }

    private func send() {
        guard canSend else { return }
        let text = draft
        let files = attachments
        if rewording {
            // Kept in the field when it could not be asked, as when a picture of the question is gone.
            if store.retry(agent.id, config: settings.engineConfig, asking: text) { stopEditing() }
            return
        }
        draft = ""
        attachments = []
        attachmentProblem = false
        editing = false
        store.send(text, attachments: files, to: agent.id, config: settings.engineConfig)
    }

    /// True while the last question is being put in other words and can still be asked again.
    private var rewording: Bool {
        editing && store.canEditQuestion(agent.id)
    }

    /// Leaves the question as it was and gives back what was being written before.
    private func stopEditing() {
        editing = false
        draft = setAside?.draft ?? ""
        attachments = setAside?.attachments ?? []
        setAside = nil
    }

    /// Puts the last question back in the message field, to be changed and asked again.
    private func editQuestion() {
        guard store.canEditQuestion(agent.id), let question = messages.last(where: { $0.role == .user }) else { return }
        if !editing { setAside = (draft, attachments) }
        attachments = []
        attachmentProblem = false
        draft = question.text
        editing = true
        composerFocused = true
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = settings.t("Attach", "Anexar")
        if settings.vaultExists {
            panel.directoryURL = URL(fileURLWithPath: settings.vaultPath)
        }
        if panel.runModal() == .OK {
            attach(panel.urls)
        }
    }

    /// Reads the files away from the main thread: a protected folder can make the read wait.
    private func attach(_ urls: [URL]) {
        Task {
            let loaded = await Task.detached { urls.compactMap { Attachment.load($0) } }.value
            add(loaded, outOf: urls.count)
        }
    }

    private func add(_ loaded: [Attachment], outOf wanted: Int) {
        guard !rewording else { return }
        let room = max(0, Attachment.maximumCount - attachments.count)
        // The warning is about the latest files only.
        attachmentProblem = loaded.count < wanted || loaded.count > room
        attachments += loaded.prefix(room)
    }

    /// An answer another agent was asked to pass on arrives as a file, in a conversation of its own.
    private func takeHandover() {
        guard let handover = navigation.handover, handover.agentID == agent.id else { return }
        navigation.handover = nil
        store.startNewConversation(agent.id)
        add([handover.attachment], outOf: 1)
        #if DEBUG
        // With `-previewHandover`, what arrived is written down, to check it without looking at the screen.
        if UserDefaults.standard.string(forKey: "previewHandover") != nil {
            let report = "agent=\(agent.name) attached=\(attachments.map(\.name)) text=\(attachments.first?.text.prefix(60) ?? "") emptyConversation=\(messages.isEmpty)\n"
            try? Data(report.utf8).write(to: AgentStore.supportFolder.appendingPathComponent("handover.txt"))
        }
        #endif
    }

    /// Pasting copied files or a copied picture attaches them. Text is pasted as always.
    /// Scrolling up while an answer arrives means reading what came before: the view stops following the end.
    private func watchScroll() {
        guard scrollMonitor == nil else { return }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            if event.scrollingDeltaY > 0, event.window?.identifier?.rawValue.hasPrefix(MenuBarSquad.windowID) == true {
                MainActor.assumeIsolated { followsEnd = false }
            }
            return event
        }
    }

    private func watchPaste() {
        guard pasteMonitor == nil else { return }
        let name = settings.t("Pasted picture", "Imagem colada") + ".jpg"
        pasteMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Caps Lock and the like do not count; only the main window with nothing over it does.
            guard event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
                  event.charactersIgnoringModifiers?.lowercased() == "v",
                  let window = event.window,
                  window.identifier?.rawValue.hasPrefix(MenuBarSquad.windowID) == true,
                  window.attachedSheet == nil else { return event }
            // Key events arrive on the main thread.
            let attaching = MainActor.assumeIsolated {
                guard composerFocused, let pasted = Attachment.pasted(from: .general) else { return false }
                Task {
                    // Reading the files can take a while, or wait on a macOS privacy prompt.
                    let loaded = await Task.detached { Attachment.load(pasted, pictureName: name) }.value
                    if case .files(let urls) = pasted {
                        add(loaded, outOf: urls.count)
                    } else {
                        add(loaded, outOf: 1)
                    }
                }
                return true
            }
            return attaching ? nil : event
        }
    }
}

private struct AttachmentChip: View {
    let name: String
    let truncated: Bool
    let isPicture: Bool
    let remove: () -> Void
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: isPicture ? "photo.fill" : "doc.text.fill").font(.system(size: 10, weight: .bold))
            Text(name).font(Theme.label(10.5)).lineLimit(1).truncationMode(.middle)
            if truncated {
                Text(settings.t("first part only", "só o início"))
                    .font(Theme.body(10.5))
                    .foregroundStyle(Theme.gold)
            }
            Button(action: remove) {
                Image(systemName: "xmark").font(.system(size: 8, weight: .heavy))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(settings.t("Remove \(name)", "Remover \(name)"))
        }
        .foregroundStyle(Theme.accent)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: 280)
        .background(Theme.accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

/// A note of the brain that opens when clicked.
private struct NoteChip: View {
    let path: String
    let symbol: String
    let tint: Color
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Button {
            BrainLink.open(path, vaultPath: settings.vaultPath)
        } label: {
            Chip(text: path, symbol: symbol, tint: tint)
                .frame(maxWidth: 360, alignment: .leading)
        }
        .buttonStyle(.plain)
        .help(settings.t("Open \(path)", "Abrir \(path)"))
    }
}

/// The copy kept of a note as it was before the agent changed it: show it, or put it back.
private struct PreviousVersionChip: View {
    let path: String
    let copy: String
    @EnvironmentObject private var settings: AppSettings
    @State private var confirming = false
    @State private var outcome: Bool?

    var body: some View {
        // Copies are cleared after a month.
        if FileManager.default.fileExists(atPath: copy) {
            Menu {
                Button(settings.t("Show in Finder", "Mostrar no Finder")) { BrainLink.reveal(copy: copy) }
                Button(settings.t("Restore this version…", "Repor esta versão…")) { confirming = true }
            } label: {
                Chip(
                    text: outcome == true ? settings.t("restored", "reposta")
                        : outcome == false ? settings.t("could not restore", "não foi possível repor")
                        : settings.t("earlier version", "versão anterior"),
                    symbol: outcome == true ? "checkmark" : "clock.arrow.circlepath",
                    tint: outcome == false ? Theme.danger : Theme.gold
                )
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(settings.t(
                "This note already existed. A copy from before the change was kept.",
                "Esta nota já existia. Ficou guardada uma cópia de antes da alteração."
            ))
            #if DEBUG
            // `-previewRestore YES` restores straight away, for checking the whole path while developing.
            .task {
                if UserDefaults.standard.bool(forKey: "previewRestore") { restore() }
            }
            #endif
            .confirmationDialog(
                settings.t("Restore the earlier version of \(path)?", "Repor a versão anterior de \(path)?"),
                isPresented: $confirming
            ) {
                Button(settings.t("Restore", "Repor")) { restore() }
                Button(settings.t("Cancel", "Cancelar"), role: .cancel) {}
            } message: {
                Text(settings.t(
                    "The note goes back to how it was before the agent changed it. The current version is kept as a copy too.",
                    "A nota volta a ficar como estava antes de o agent a alterar. A versão atual também fica guardada numa cópia."
                ))
            }
        }
    }

    private func restore() {
        let vault = settings.vaultPath
        let copy = copy
        let path = path
        Task {
            outcome = await Task.detached {
                (try? BrainBackup.restore(copy: copy, to: path, vaultPath: vault)) != nil
            }.value
        }
    }
}

/// Past conversations with one agent.
private struct HistoryList: View {
    let agent: Agent
    let conversations: [Conversation]
    let currentID: UUID
    let close: () -> Void
    let rename: (Conversation) -> Void

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: AgentStore
    @State private var query = ""

    private var shown: [Conversation] {
        let needle = BrainVault.fold(query.trimmingCharacters(in: .whitespaces))
        guard !needle.isEmpty else { return conversations }
        return conversations.filter { conversation in
            BrainVault.fold(conversation.title).contains(needle)
                || conversation.messages.contains { BrainVault.fold($0.text).contains(needle) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: settings.t("Conversations with \(agent.name)", "Conversas com \(agent.name)"))
            TextField(settings.t("Search", "Procurar"), text: $query)
                .textFieldStyle(.plain)
                .font(Theme.body(13))
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .card(cornerRadius: 8)
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(shown) { conversation in
                        HistoryRow(
                            conversation: conversation,
                            isCurrent: conversation.id == currentID,
                            open: {
                                store.selectConversation(conversation.id, agentID: agent.id)
                                close()
                            },
                            delete: { store.deleteConversation(conversation.id, agentID: agent.id) }
                        )
                        .contextMenu {
                            Button(settings.t("Rename…", "Mudar o nome…")) { rename(conversation) }
                            Button(settings.t("Copy as Markdown", "Copiar em Markdown")) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(
                                    conversation.markdown(agentName: agent.name, ownerName: settings.t("Me", "Eu")),
                                    forType: .string
                                )
                            }
                        }
                    }
                    if shown.isEmpty {
                        Text(settings.t("Nothing found.", "Nada encontrado."))
                            .font(Theme.body(12.5))
                            .foregroundStyle(Theme.muted)
                            .padding(.vertical, 14)
                    }
                }
            }
            .frame(maxHeight: 330)
        }
        .padding(14)
        .frame(width: 360)
        .background(Theme.background)
    }
}

private struct HistoryRow: View {
    let conversation: Conversation
    let isCurrent: Bool
    let open: () -> Void
    let delete: () -> Void

    @EnvironmentObject private var settings: AppSettings
    @State private var hovering = false
    /// The bin was pressed once: pressing again deletes.
    @State private var confirming = false

    var body: some View {
        HStack(spacing: 8) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(conversation.title.isEmpty ? settings.t("Conversation", "Conversa") : conversation.title)
                        .font(Theme.body(13, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Text(detail)
                        .font(Theme.body(11))
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if confirming {
                // Nothing brings a deleted conversation back: it takes a second press.
                Button(settings.t("Delete?", "Apagar?"), action: delete)
                    .buttonStyle(.plain)
                    .font(Theme.label(10.5))
                    .foregroundStyle(Theme.danger)
                    .help(settings.t("Press again to delete this conversation for good.", "Carrega outra vez para apagar esta conversa de vez."))
            } else if hovering {
                Button {
                    confirming = true
                } label: {
                    Image(systemName: "trash").font(.system(size: 11, weight: .bold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.danger)
                .help(settings.t("Delete this conversation", "Apagar esta conversa"))
                .accessibilityLabel(settings.t("Delete this conversation", "Apagar esta conversa"))
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isCurrent ? Theme.accent.opacity(0.16) : hovering ? Theme.text.opacity(0.06) : .clear)
        )
        .onHover { hovering = $0 }
    }

    private var detail: String {
        let when = conversation.updatedAt.formatted(
            Date.RelativeFormatStyle(presentation: .named, locale: settings.language.locale)
        )
        let count = conversation.messages.filter { $0.role != .error }.count
        let messages = count == 1
            ? settings.t("1 message", "1 mensagem")
            : settings.t("\(count) messages", "\(count) mensagens")
        return "\(when) · \(messages)"
    }
}

/// The notes an agent created or changed.
private struct WritesList: View {
    let writes: [BrainWrite]
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: settings.t("Written in your brain", "Gravado no teu cérebro"))
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(writes) { write in
                        HStack(spacing: 6) {
                            Button {
                                BrainLink.open(write.path, vaultPath: settings.vaultPath)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(write.path)
                                        .font(Theme.label(11))
                                        .foregroundStyle(Theme.text)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Text(write.date.formatted(
                                        Date.FormatStyle(date: .abbreviated, time: .shortened, locale: settings.language.locale)
                                    ))
                                    .font(Theme.body(11))
                                    .foregroundStyle(Theme.muted)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 7)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if let copy = write.previous {
                                PreviousVersionChip(path: write.path, copy: copy)
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: 330)
            Text(settings.t(
                "Click a note to open it. When a note already existed, a copy from before the change is kept for 30 days.",
                "Clica numa nota para a abrir. Quando a nota já existia, fica guardada durante 30 dias uma cópia de antes da alteração."
            ))
            .font(Theme.body(11))
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(width: 380)
        .background(Theme.background)
    }
}

private struct MessageRow: View {
    let message: ChatMessage
    let agent: Agent
    let isLast: Bool
    let edit: () -> Void

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: AgentStore
    @EnvironmentObject private var navigation: Navigation
    @State private var hovering = false
    @State private var copied = false
    @State private var saveFailed = false

    private var streaming: Bool {
        isLast && store.isRunningHere(agent.id)
    }

    /// `-previewActions YES` shows the buttons under each answer without the pointer over it.
    private var alwaysShowsActions: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "previewActions")
        #else
        return false
        #endif
    }

    var body: some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 80)
                VStack(alignment: .trailing, spacing: 5) {
                    Text(message.text)
                        .font(Theme.body(14))
                        .lineSpacing(3)
                        .foregroundStyle(Theme.onAccent)
                        .textSelection(.enabled)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    if let pictures = message.images, !pictures.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(pictures, id: \.self) { name in
                                PictureThumbnail(url: store.pictureURL(name, agentID: agent.id))
                            }
                        }
                    }
                    ForEach(message.attachments ?? [], id: \.self) { name in
                        Chip(text: name, symbol: "paperclip", tint: Theme.accent)
                    }
                }
            }
        case .agent:
            HStack(alignment: .top, spacing: 10) {
                PixelAvatar(agent: agent, mood: streaming ? .talking : .idle, size: 34, animated: streaming, showsShadow: false)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 6) {
                    MarkdownView(text: message.text)
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .card(cornerRadius: 14)
                    if !streaming {
                        notes
                        actions
                            .opacity(hovering || message.savedPath != nil || saveFailed || alwaysShowsActions ? 1 : 0)
                    }
                }
                Spacer(minLength: 40)
            }
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
        case .error:
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                Text(message.text).textSelection(.enabled)
                if isLast, store.canRetry(agent.id) {
                    Spacer(minLength: 8)
                    Button(settings.t("Try again", "Tentar de novo")) {
                        store.retry(agent.id, config: settings.engineConfig)
                    }
                    .buttonStyle(MiniButtonStyle())
                }
            }
            .font(Theme.body(13))
            .foregroundStyle(Theme.danger)
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .background(Theme.danger.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.leading, 44)
        }
    }

    /// The notes behind this reply: what was written, then what was read.
    @ViewBuilder
    private var notes: some View {
        let written = message.written ?? []
        let sources = message.sources ?? []
        if !written.isEmpty || !sources.isEmpty {
            FlowLayout(spacing: 5) {
                ForEach(written, id: \.self) { path in
                    NoteChip(path: path, symbol: "square.and.pencil", tint: Theme.pink)
                    if let copy = message.previous?[path] {
                        PreviousVersionChip(path: path, copy: copy)
                    }
                }
                ForEach(sources.prefix(6), id: \.self) { path in
                    NoteChip(path: path, symbol: "doc.text.fill", tint: Theme.mint)
                }
                if sources.count > 6 {
                    Chip(text: "+\(sources.count - 6)", tint: Theme.mint)
                }
            }
            .padding(.leading, 2)
        }
    }

    private var actions: some View {
        HStack(spacing: 6) {
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(message.text, forType: .string)
                copied = true
                Task {
                    try? await Task.sleep(for: .seconds(1.4))
                    copied = false
                }
            } label: {
                Label(copied ? settings.t("Copied", "Copiado") : settings.t("Copy", "Copiar"), systemImage: copied ? "checkmark" : "doc.on.doc")
            }
            .buttonStyle(MiniButtonStyle())

            if isLast, store.canAskAgain(agent.id) {
                Button {
                    store.retry(agent.id, config: settings.engineConfig)
                } label: {
                    Label(settings.t("Ask again", "Perguntar de novo"), systemImage: "arrow.clockwise")
                }
                .buttonStyle(MiniButtonStyle())
                .help(settings.t("Replaces this answer with a new one.", "Troca esta resposta por uma nova."))
            }
            if isLast, store.canEditQuestion(agent.id) {
                Button(action: edit) {
                    Label(settings.t("Edit question", "Editar pergunta"), systemImage: "pencil")
                }
                .buttonStyle(MiniButtonStyle())
                .help(settings.t("Change your last question and ask it again.", "Muda a tua última pergunta e volta a perguntar."))
            }

            let others = store.agents.filter { $0.id != agent.id }
            if !others.isEmpty {
                Menu {
                    ForEach(others) { other in
                        Button(other.name) { navigation.pass(message.text, from: agent, to: other.id) }
                    }
                } label: {
                    Label(settings.t("Pass to…", "Passar a…"), systemImage: "arrowshape.turn.up.right")
                }
                .menuStyle(.button)
                .buttonStyle(MiniButtonStyle())
                .menuIndicator(.hidden)
                .fixedSize()
                .help(settings.t(
                    "Opens a new conversation with another agent, with this answer attached.",
                    "Abre uma conversa nova com outro agent, com esta resposta anexada."
                ))
            }

            if agent.brainAccess == .readWrite, settings.vaultExists {
                if let path = message.savedPath {
                    NoteChip(path: path, symbol: "checkmark.circle.fill", tint: Theme.mint)
                } else {
                    Button {
                        let text = message.text
                        let name = agent.name
                        let vault = settings.vaultPath
                        Task {
                            let path = await Task.detached {
                                try? BrainVault.saveToInbox(text: text, agentName: name, vaultPath: vault)
                            }.value
                            if let path {
                                saveFailed = false
                                store.markSaved(messageID: message.id, agentID: agent.id, path: path)
                            } else {
                                saveFailed = true
                            }
                        }
                    } label: {
                        Label(settings.t("Save to brain", "Guardar no cérebro"), systemImage: "brain.fill")
                    }
                    .buttonStyle(MiniButtonStyle())
                }
                if saveFailed {
                    Text(settings.t("Could not save", "Não foi possível guardar"))
                        .font(Theme.label(10))
                        .foregroundStyle(Theme.danger)
                }
            }
        }
        .padding(.leading, 4)
    }
}

/// A picture sent with a message. A click opens it.
private struct PictureThumbnail: View {
    let url: URL
    @EnvironmentObject private var settings: AppSettings
    @State private var picture: NSImage?

    var body: some View {
        Button {
            NSWorkspace.shared.open(url)
        } label: {
            Group {
                if let picture {
                    Image(nsImage: picture).resizable().scaledToFill()
                } else {
                    Theme.surface
                }
            }
            .frame(width: 96, height: 72)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.border))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(settings.t("Attached picture", "Imagem anexada"))
        .help(settings.t("Open the picture", "Abrir a imagem"))
        .task {
            let url = url
            let data = await Task.detached { try? Data(contentsOf: url) }.value
            picture = data.flatMap(NSImage.init(data:))
        }
    }
}

private struct MiniButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.label(10))
            .foregroundStyle(Theme.muted)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(Theme.text.opacity(configuration.isPressed ? 0.14 : 0.06), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .contentShape(Rectangle())
    }
}

/// Shown while the agent has not started writing: what it is doing right now.
private struct ThinkingRow: View {
    let agent: Agent
    let run: RunState
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            PixelAvatar(agent: agent, mood: .thinking, size: 34, showsShadow: false)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 9) {
                    PixelDots()
                    Text(activityText)
                        .font(Theme.label(11))
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .contentTransition(.opacity)
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
                .card(cornerRadius: 14)
                .animation(.easeOut(duration: 0.2), value: run.activity)

                if !run.sources.isEmpty {
                    FlowLayout(spacing: 5) {
                        ForEach(run.sources, id: \.self) { path in
                            Chip(text: path, symbol: "doc.text.fill", tint: Theme.mint)
                        }
                    }
                }
            }
            Spacer(minLength: 40)
        }
    }

    private var activityText: String {
        guard let activity = run.activity else {
            return settings.t("thinking", "a pensar")
        }
        let detail = shorten(activity.detail)
        let verb: String
        switch activity.tool {
        case "Read": verb = settings.t("reading", "a ler")
        case "Glob", "Grep", "Search": verb = settings.t("searching the brain", "a procurar no cérebro")
        case "Index": verb = settings.t("getting to know your notes", "a conhecer as tuas notas")
        case "Write", "Edit": verb = settings.t("writing", "a gravar")
        default: verb = settings.t("working", "a trabalhar")
        }
        return detail.isEmpty ? verb : "\(verb) · \(detail)"
    }

    private func shorten(_ detail: String) -> String {
        if !settings.vaultPath.isEmpty, detail.hasPrefix(settings.vaultPath) {
            return String(detail.dropFirst(settings.vaultPath.count))
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        }
        return detail
    }
}

/// Three squares that light up in turn.
private struct PixelDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.22)) { timeline in
            let active = reduceMotion ? 1 : Int(timeline.date.timeIntervalSinceReferenceDate / 0.22) % 3
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { index in
                    Rectangle()
                        .fill(index == active ? Theme.accent : Theme.border)
                        .frame(width: 6, height: 6)
                        .offset(y: index == active ? -2 : 0)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
