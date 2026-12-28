import AppKit
import SwiftUI

/// A conversation with one agent.
struct ChatView: View {
    let agent: Agent

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: AgentStore
    @EnvironmentObject private var navigation: Navigation
    @State private var draft = ""
    @FocusState private var composerFocused: Bool

    private var messages: [ChatMessage] { store.messages(for: agent.id) }
    private var running: Bool { store.isRunning(agent.id) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Theme.border).frame(height: 1)

            if messages.isEmpty {
                welcome
            } else {
                transcript
            }

            composer
        }
        .onAppear { composerFocused = true }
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
                }
            }
            Spacer(minLength: 10)
            Button {
                store.clearConversation(agent.id)
            } label: {
                Label(settings.t("New conversation", "Nova conversa"), systemImage: "arrow.counterclockwise")
            }
            .buttonStyle(SoftButtonStyle())
            .disabled(messages.isEmpty)
            .opacity(messages.isEmpty ? 0.4 : 1)

            Button {
                navigation.editing = agent
            } label: {
                Label(settings.t("Edit", "Editar"), systemImage: "slider.horizontal.3")
            }
            .buttonStyle(SoftButtonStyle())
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
                PixelAvatar(agent: agent, mood: running ? store.mood(for: agent.id) : .idle, size: 128)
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
                    ForEach(messages) { message in
                        MessageRow(message: message, agent: agent)
                            .transition(.asymmetric(
                                insertion: .move(edge: .bottom).combined(with: .opacity),
                                removal: .opacity
                            ))
                    }
                    if let run = store.runs[agent.id], !run.hasText {
                        ThinkingRow(agent: agent, run: run)
                            .transition(.opacity)
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
                .frame(maxWidth: 860, alignment: .leading)
                .frame(maxWidth: .infinity)
                .animation(.spring(response: 0.38, dampingFraction: 0.82), value: messages.count)
            }
            .onAppear { proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: messages.last?.text.count) { proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: messages.count) {
                withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: store.runs[agent.id]) { proxy.scrollTo("end", anchor: .bottom) }
        }
    }

    // MARK: Composer

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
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
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .opacity(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 18)
        .frame(maxWidth: 908)
        .frame(maxWidth: .infinity)
        .background(Theme.background.opacity(0.82))
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: running)
    }

    private func send() {
        guard !running else { return }
        let text = draft
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        draft = ""
        store.send(text, to: agent.id, config: settings.engineConfig)
    }
}

private struct MessageRow: View {
    let message: ChatMessage
    let agent: Agent

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: AgentStore
    @State private var hovering = false
    @State private var copied = false
    @State private var saveFailed = false

    private var streaming: Bool {
        store.isRunning(agent.id) && store.messages(for: agent.id).last?.id == message.id
    }

    var body: some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 80)
                Text(message.text)
                    .font(Theme.body(14))
                    .lineSpacing(3)
                    .foregroundStyle(Theme.onAccent)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
                        actions
                            .opacity(hovering || message.savedPath != nil || saveFailed ? 1 : 0)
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
            }
            .font(Theme.body(13))
            .foregroundStyle(Theme.danger)
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .background(Theme.danger.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.leading, 44)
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

            if agent.brainAccess == .readWrite, settings.vaultExists {
                if let path = message.savedPath {
                    Label(path, systemImage: "checkmark.circle.fill")
                        .font(Theme.label(10))
                        .foregroundStyle(Theme.mint)
                        .lineLimit(1)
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
