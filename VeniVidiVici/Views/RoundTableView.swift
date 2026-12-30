import SwiftUI

/// One question for several agents at once, with their answers side by side.
struct RoundTableView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: AgentStore
    @EnvironmentObject private var navigation: Navigation
    @State private var draft = ""
    @State private var invited: Set<UUID> = []
    @FocusState private var focused: Bool

    private var guests: [Agent] {
        store.agents.filter { invited.contains($0.id) && !store.isRunning($0.id) }
    }

    private var canAsk: Bool {
        !guests.isEmpty && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    SectionLabel(text: settings.t("One question, several specialists", "Uma pergunta, vários especialistas"))
                    Text(settings.t("Round table", "Mesa redonda"))
                        .font(Theme.title(34))
                        .foregroundStyle(Theme.text)
                    Text(settings.t(
                        "Choose who sits at the table and ask once. Each agent answers in a conversation of its own.",
                        "Escolhe quem se senta à mesa e pergunta uma vez. Cada agent responde numa conversa própria."
                    ))
                    .font(Theme.body(14.5))
                    .foregroundStyle(Theme.muted)
                }

                if store.agents.isEmpty {
                    Text(settings.t("Create an agent first.", "Cria primeiro um agent."))
                        .font(Theme.body(14))
                        .foregroundStyle(Theme.muted)
                } else {
                    invitations
                    composer
                }

                if let round = navigation.round {
                    answers(round)
                }
            }
            .padding(.horizontal, 34)
            .padding(.top, 50)
            .padding(.bottom, 34)
            .frame(maxWidth: 1180, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            focused = true
            // Who was invited is remembered while a seat's conversation is open.
            invited = navigation.invited.intersection(store.agents.map(\.id))
            watch()
        }
        .onChange(of: invited) { navigation.invited = invited }
        .onChange(of: navigation.round) { watch() }
        .onDisappear { store.watch([]) }
        #if DEBUG
        .task {
            // Asks straight away, for checking the interface while developing: `-previewSeats 0,2 -previewMessage "..."`.
            let defaults = UserDefaults.standard
            guard let message = defaults.string(forKey: "previewMessage"),
                  let seats = defaults.string(forKey: "previewSeats") else { return }
            let chosen = seats.split(separator: ",").compactMap { Int($0) }.filter(store.agents.indices.contains)
            invited = Set(chosen.map { store.agents[$0].id })
            draft = message
            try? await Task.sleep(for: .seconds(1))
            ask()
            // `-previewSummary 3` then asks that agent to compare the answers.
            guard let index = defaults.object(forKey: "previewSummary") as? Int ?? Int(defaults.string(forKey: "previewSummary") ?? ""),
                  store.agents.indices.contains(index) else { return }
            while let round = navigation.round, round.seats.contains(where: { store.isRunning($0.agentID) }) {
                try? await Task.sleep(for: .seconds(1))
            }
            if let round = navigation.round { summarise(round, with: store.agents[index]) }
        }
        #endif
    }

    /// Answers shown here are read as they arrive.
    private func watch() {
        let round = navigation.round
        let conversations = Set((round?.seats ?? []).map(\.conversationID) + [round?.summary?.conversationID].compactMap { $0 })
        store.roundConversations = conversations
        store.watch(conversations)
    }

    private var invitations: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                SectionLabel(text: settings.t("At the table", "À mesa"))
                Button(settings.t("Everyone", "Todos")) { invited = Set(store.agents.map(\.id)) }
                    .buttonStyle(.plain)
                    .font(Theme.label(10))
                    .foregroundStyle(Theme.accent)
                Button(settings.t("Nobody", "Ninguém")) { invited = [] }
                    .buttonStyle(.plain)
                    .font(Theme.label(10))
                    .foregroundStyle(Theme.accent)
            }
            FlowLayout(spacing: 7) {
                ForEach(store.agents) { agent in
                    let selected = invited.contains(agent.id)
                    let busy = store.isRunning(agent.id)
                    Button {
                        if selected { invited.remove(agent.id) } else { invited.insert(agent.id) }
                    } label: {
                        HStack(spacing: 7) {
                            PixelAvatar(agent: agent, size: 22, animated: false, showsShadow: false)
                            Text(agent.name)
                                .font(Theme.body(12.5, weight: .semibold))
                                .lineLimit(1)
                            if busy {
                                Image(systemName: "bolt.fill").font(.system(size: 9, weight: .bold))
                            }
                        }
                        .foregroundStyle(selected ? Theme.onAccent : Theme.text)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(selected ? Theme.accent : Theme.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(selected ? .clear : Theme.border)
                        )
                        .opacity(busy ? 0.55 : 1)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .help(busy ? settings.t("Busy: it sits this one out.", "Ocupado: fica de fora desta.") : agent.role)
                }
            }
            .animation(.easeOut(duration: 0.12), value: invited)
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField(settings.t("Ask the table…", "Pergunta à mesa…"), text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(Theme.body(14.5))
                .lineLimit(1...6)
                .focused($focused)
                .onSubmit(ask)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .card(cornerRadius: 12)
            Button(action: ask) {
                Label(settings.t("Ask", "Perguntar"), systemImage: "paperplane.fill")
            }
            .buttonStyle(PixelButtonStyle())
            .disabled(!canAsk)
            .opacity(canAsk ? 1 : 0.45)
        }
    }

    private func ask() {
        guard canAsk else { return }
        let question = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = settings.t("Round table", "Mesa redonda") + " · " + Conversation.title(from: question)
        let config = settings.engineConfig
        var seats: [Round.Seat] = []
        for agent in guests {
            if let conversation = store.send(question, to: agent.id, config: config, newConversationTitle: title) {
                seats.append(Round.Seat(agentID: agent.id, conversationID: conversation))
            }
        }
        guard !seats.isEmpty else { return }
        draft = ""
        navigation.round = Round(question: question, seats: seats)
    }

    private func answers(_ round: Round) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(round.question)
                .font(Theme.body(15, weight: .semibold))
                .foregroundStyle(Theme.text)
                .textSelection(.enabled)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
                ForEach(round.seats) { seat in
                    if let agent = store.agent(seat.agentID) {
                        SeatCard(agent: agent, conversationID: seat.conversationID)
                    }
                }
            }
            summary(round)
        }
    }

    /// The answers that arrived, with who gave them.
    private func given(_ round: Round) -> [(name: String, text: String)] {
        round.seats.compactMap { seat in
            guard let agent = store.agent(seat.agentID),
                  let reply = store.conversation(seat.conversationID, agentID: seat.agentID)?
                      .firstAnswer.last(where: { $0.role == .agent && !$0.text.isEmpty }) else { return nil }
            return (agent.name, reply.text)
        }
    }

    @ViewBuilder
    private func summary(_ round: Round) -> some View {
        let summarising = round.summary.map { store.runs[$0.agentID]?.conversationID == $0.conversationID } ?? false
        if let seat = round.summary, let agent = store.agent(seat.agentID) {
            SectionLabel(text: settings.t("Summary", "Síntese"))
                .padding(.top, 6)
            SeatCard(agent: agent, conversationID: seat.conversationID)
        }
        if !summarising,
           given(round).count > 1,
           !round.seats.contains(where: { store.runs[$0.agentID]?.conversationID == $0.conversationID }) {
            Menu {
                ForEach(store.agents.filter { !store.isRunning($0.id) }) { agent in
                    Button(agent.name) { summarise(round, with: agent) }
                }
            } label: {
                Label(
                    round.summary == nil
                        ? settings.t("Compare the answers with…", "Comparar as respostas com…")
                        : settings.t("Compare again with…", "Comparar de novo com…"),
                    systemImage: "text.badge.checkmark"
                )
                    .font(Theme.body(13, weight: .semibold))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .padding(.top, 4)
            .help(settings.t(
                "One agent reads every answer and says where they agree, where they differ and what it recommends.",
                "Um agent lê todas as respostas e diz em que concordam, em que diferem e o que recomenda."
            ))
        }
    }

    private func summarise(_ round: Round, with agent: Agent) {
        let request = Round.summaryRequest(question: round.question, answers: given(round), portuguese: settings.language == .pt)
        let title = settings.t("Summary", "Síntese") + " · " + Conversation.title(from: round.question)
        guard navigation.round == round,
              let conversation = store.send(request, to: agent.id, config: settings.engineConfig, newConversationTitle: title) else { return }
        navigation.round?.summary = Round.Seat(agentID: agent.id, conversationID: conversation)
    }
}

/// What one agent answered at the round table.
private struct SeatCard: View {
    let agent: Agent
    let conversationID: UUID
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: AgentStore
    @EnvironmentObject private var navigation: Navigation

    var body: some View {
        let conversation = store.conversation(conversationID, agentID: agent.id)
        // Only what answers the table's question: the conversation may have gone on since.
        let answer = conversation?.firstAnswer ?? []
        let wentOn = (conversation?.messages.filter { $0.role == .user }.count ?? 0) > 1
        let running = store.runs[agent.id]?.conversationID == conversationID && !wentOn
        let reply = answer.last { $0.role == .agent && !$0.text.isEmpty }
        let failure = answer.last?.role == .error ? answer.last : nil
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                PixelAvatar(agent: agent, mood: running ? store.mood(for: agent.id) : .idle, size: 34, animated: running, showsShadow: false)
                VStack(alignment: .leading, spacing: 1) {
                    Text(agent.name)
                        .font(Theme.body(14, weight: .bold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    if !agent.role.isEmpty {
                        Text(agent.role)
                            .font(Theme.body(11))
                            .foregroundStyle(Theme.muted)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 6)
                if running {
                    Button(settings.t("Stop", "Parar")) { store.stop(agent.id) }
                        .buttonStyle(SoftButtonStyle(tint: Theme.danger))
                } else if conversation != nil {
                    Button {
                        store.selectConversation(conversationID, agentID: agent.id)
                        navigation.selectedAgentID = agent.id
                    } label: {
                        Label(settings.t("Open", "Abrir"), systemImage: "arrow.up.right")
                    }
                    .buttonStyle(SoftButtonStyle())
                    .help(settings.t("Continue this conversation with \(agent.name)", "Continuar esta conversa com \(agent.name)"))
                }
            }

            if let reply {
                MarkdownView(text: reply.text)
                    .foregroundStyle(Theme.text)
            }
            if running, reply == nil {
                Text(settings.t("thinking…", "a pensar…"))
                    .font(Theme.label(11))
                    .foregroundStyle(Theme.muted)
            }
            if let failure {
                Label(failure.text, systemImage: "exclamationmark.triangle.fill")
                    .font(Theme.body(12.5))
                    .foregroundStyle(Theme.danger)
                    .textSelection(.enabled)
            }
            if wentOn {
                Text(settings.t("The conversation went on. Open it to read the rest.", "A conversa continuou. Abre-a para ler o resto."))
                    .font(Theme.body(12))
                    .foregroundStyle(Theme.muted)
            }
            if !running, reply == nil, failure == nil {
                Text(conversation == nil
                    ? settings.t("This conversation was deleted.", "Esta conversa foi apagada.")
                    : settings.t("No answer.", "Sem resposta."))
                    .font(Theme.body(12.5))
                    .foregroundStyle(Theme.muted)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .card(cornerRadius: 14)
    }
}
