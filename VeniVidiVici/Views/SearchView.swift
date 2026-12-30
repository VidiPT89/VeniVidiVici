import SwiftUI

/// Looks for a word or a phrase in the conversations of every agent.
struct SearchView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: AgentStore
    @EnvironmentObject private var navigation: Navigation
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var hits: [SearchHit] = []
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.accent)
                TextField(settings.t("Search every conversation", "Procurar em todas as conversas"), text: $query)
                    .textFieldStyle(.plain)
                    .font(Theme.body(14.5))
                    .focused($focused)
                    // What is typed right now, not what was found a moment ago.
                    .onSubmit { if let first = store.search(query, limit: 1).first { open(first) } }
                Button(settings.t("Close", "Fechar")) { dismiss() }
                    .buttonStyle(SoftButtonStyle())
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .card(cornerRadius: 12)

            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(hits) { hit in
                        if let agent = store.agent(hit.agentID) {
                            SearchRow(agent: agent, hit: hit) { open(hit) }
                        }
                    }
                    if hits.isEmpty {
                        Text(query.trimmingCharacters(in: .whitespaces).isEmpty
                            ? settings.t("Type to look in what you asked and in what the agents answered.", "Escreve para procurar no que perguntaste e no que os agents responderam.")
                            : settings.t("Nothing found.", "Nada encontrado."))
                            .font(Theme.body(12.5))
                            .foregroundStyle(Theme.muted)
                            .padding(.vertical, 24)
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 600, height: 480)
        .background(Theme.background)
        .task(id: query) {
            // Not on every key: the whole history of every agent is read.
            try? await Task.sleep(for: .milliseconds(160))
            if !Task.isCancelled { hits = store.search(query) }
        }
        .onAppear {
            focused = true
            #if DEBUG
            query = UserDefaults.standard.string(forKey: "previewQuery") ?? ""
            #endif
        }
    }

    private func open(_ hit: SearchHit) {
        store.selectConversation(hit.conversationID, agentID: hit.agentID)
        navigation.showingRoundTable = false
        navigation.selectedAgentID = hit.agentID
        dismiss()
    }
}

private struct SearchRow: View {
    let agent: Agent
    let hit: SearchHit
    let open: () -> Void
    @EnvironmentObject private var settings: AppSettings
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: 10) {
                PixelAvatar(agent: agent, size: 30, animated: false, showsShadow: false)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(hit.title.isEmpty ? settings.t("Conversation", "Conversa") : hit.title)
                            .font(Theme.body(13, weight: .semibold))
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        Text(agent.name + " · " + hit.date.formatted(
                            Date.RelativeFormatStyle(presentation: .named, locale: settings.language.locale)
                        ))
                        .font(Theme.body(11))
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                    }
                    Text(hit.snippet)
                        .font(Theme.body(12))
                        .foregroundStyle(Theme.muted)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(hovering ? Theme.text.opacity(0.06) : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
