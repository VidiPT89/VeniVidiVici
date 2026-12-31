import SwiftUI

struct MainView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: AgentStore
    @EnvironmentObject private var navigation: Navigation

    var body: some View {
        HStack(spacing: 0) {
            Sidebar()
                .frame(width: 248)

            ZStack {
                PixelBackdrop(density: 46, intensity: 0.55)
                if let agent = store.agent(navigation.selectedAgentID) {
                    ChatView(agent: agent)
                        .id(agent.id)
                        .transition(.asymmetric(
                            insertion: .move(edge: .trailing).combined(with: .opacity),
                            removal: .opacity
                        ))
                } else if navigation.showingRoundTable {
                    RoundTableView()
                        .transition(.opacity)
                } else {
                    SquadView()
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
        }
        .ignoresSafeArea()
        .animation(.spring(response: 0.42, dampingFraction: 0.86), value: navigation.selectedAgentID)
        .animation(.easeOut(duration: 0.2), value: navigation.showingRoundTable)
        .onAppear { store.visibleAgentID = navigation.selectedAgentID }
        .onChange(of: navigation.selectedAgentID) { store.visibleAgentID = navigation.selectedAgentID }
        // With the window closed, nothing is on screen: replies count as unread.
        .onDisappear { store.visibleAgentID = nil }
        .sheet(item: $navigation.editing) { agent in
            AgentEditorView(agent: agent, isNew: store.agent(agent.id) == nil)
        }
        .sheet(isPresented: $navigation.showingSettings) {
            SettingsView()
        }
        .sheet(isPresented: $navigation.showingSearch) {
            SearchView()
        }
        .confirmationDialog(
            settings.t("Delete \(navigation.deleting?.name ?? "")?", "Apagar \(navigation.deleting?.name ?? "")?"),
            isPresented: Binding(get: { navigation.deleting != nil }, set: { if !$0 { navigation.deleting = nil } }),
            presenting: navigation.deleting
        ) { agent in
            Button(settings.t("Delete agent and conversations", "Apagar agent e conversas"), role: .destructive) {
                if navigation.selectedAgentID == agent.id { navigation.selectedAgentID = nil }
                store.delete(agent)
            }
            Button(settings.t("Cancel", "Cancelar"), role: .cancel) {}
        } message: { _ in
            Text(settings.t(
                "The agent and its conversations are removed from this app. Notes in your Second Brain stay untouched.",
                "O agent e as conversas são removidos desta app. As notas do teu Segundo Cérebro ficam intactas."
            ))
        }
    }
}

private struct Sidebar: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: AgentStore
    @EnvironmentObject private var navigation: Navigation

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            AppLogo(size: 54)
                .padding(.top, 44)
                .padding(.horizontal, 18)
                .padding(.bottom, 12)

            HStack(spacing: 5) {
                PixelWord(word: "VENI", color: Theme.gold, pixel: 2.6)
                PixelWord(word: "VIDI", color: Theme.pink, pixel: 2.6)
                PixelWord(word: "VICI", color: Theme.mint, pixel: 2.6)
            }
            .accessibilityElement()
            .accessibilityLabel("VeniVidiVici")
            .padding(.horizontal, 18)
            .padding(.bottom, 22)

            SidebarRow(
                isSelected: navigation.selectedAgentID == nil && !navigation.showingRoundTable,
                action: navigation.showSquad
            ) {
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 30, height: 30)
                    .foregroundStyle(Theme.accent)
                Text(settings.t("The squad", "O esquadrão"))
                    .font(Theme.body(13.5, weight: .semibold))
                Spacer()
                Text("\(store.agents.count)")
                    .font(Theme.label(10.5))
                    .foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 10)

            SidebarRow(
                isSelected: navigation.selectedAgentID == nil && navigation.showingRoundTable,
                action: navigation.showRoundTable
            ) {
                Image(systemName: "bubble.left.and.bubble.right.fill")
                    .font(.system(size: 12, weight: .bold))
                    .frame(width: 30, height: 30)
                    .foregroundStyle(Theme.accent)
                Text(settings.t("Round table", "Mesa redonda"))
                    .font(Theme.body(13.5, weight: .semibold))
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.top, 3)

            SidebarRow(isSelected: false, action: { navigation.showingSearch = true }) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 30, height: 30)
                    .foregroundStyle(Theme.accent)
                Text(settings.t("Search", "Procurar"))
                    .font(Theme.body(13.5, weight: .semibold))
                Spacer()
                Text("⌘F")
                    .font(Theme.label(10.5))
                    .foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 10)
            .padding(.top, 3)

            SectionLabel(text: "Agents")
                .padding(.horizontal, 18)
                .padding(.top, 20)
                .padding(.bottom, 8)

            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(store.agents) { agent in
                        SidebarRow(
                            isSelected: navigation.selectedAgentID == agent.id,
                            action: { navigation.selectedAgentID = agent.id }
                        ) {
                            PixelAvatar(agent: agent, mood: store.mood(for: agent.id), size: 30, animated: store.isRunning(agent.id), showsShadow: false)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(agent.name)
                                    .font(Theme.body(13.5, weight: .semibold))
                                    .lineLimit(1)
                                if store.isRunning(agent.id) {
                                    Text(settings.t("working…", "a trabalhar…"))
                                        .font(Theme.label(9.5))
                                        .foregroundStyle(Theme.mint)
                                } else if !agent.role.isEmpty {
                                    Text(agent.role)
                                        .font(Theme.body(11))
                                        .foregroundStyle(Theme.muted)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 0)
                            if store.unread.contains(agent.id) {
                                Rectangle()
                                    .fill(Theme.gold)
                                    .frame(width: 7, height: 7)
                                    .accessibilityLabel(settings.t("New reply", "Resposta nova"))
                            }
                        }
                        .contextMenu { AgentMenu(agent: agent) }
                    }
                }
                .padding(.horizontal, 10)
                .animation(.spring(response: 0.4, dampingFraction: 0.8), value: store.agents.map(\.id))
            }

            VStack(spacing: 10) {
                if store.setAside > 0 {
                    Label(
                        store.setAside == 1
                            ? settings.t("1 agent could not be read and was left out. The squad as it was is kept in the app's folder.", "1 agent não se conseguiu ler e ficou de fora. O esquadrão como estava ficou guardado na pasta da app.")
                            : settings.t("\(store.setAside) agents could not be read and were left out. The squad as it was is kept in the app's folder.", "\(store.setAside) agents não se conseguiram ler e ficaram de fora. O esquadrão como estava ficou guardado na pasta da app."),
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(Theme.body(11.5))
                    .foregroundStyle(Theme.gold)
                    .fixedSize(horizontal: false, vertical: true)
                }
                if store.saveFailed {
                    Label(
                        settings.t("Could not save. Check the disk: what you do now may be lost.", "Não consegui gravar. Vê o disco: o que fizeres agora pode perder-se."),
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(Theme.body(11.5))
                    .foregroundStyle(Theme.gold)
                    .fixedSize(horizontal: false, vertical: true)
                }
                Button {
                    navigation.startNewAgent()
                } label: {
                    Label(settings.t("New agent", "Novo agent"), systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PixelButtonStyle())

                Button {
                    navigation.showingSettings = true
                } label: {
                    Label(settings.t("Settings", "Definições"), systemImage: "gearshape.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SoftButtonStyle())
            }
            .padding(14)
        }
        .frame(maxHeight: .infinity)
        .background(Theme.sidebar)
        .overlay(alignment: .trailing) {
            Rectangle().fill(Theme.border).frame(width: 1)
        }
    }
}

private struct SidebarRow<Content: View>: View {
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder let content: () -> Content
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) { content() }
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(isSelected ? Theme.accent.opacity(0.16) : hovering ? Theme.text.opacity(0.06) : .clear)
                )
                .overlay(alignment: .leading) {
                    if isSelected {
                        Rectangle()
                            .fill(Theme.accent)
                            .frame(width: 3, height: 18)
                            .offset(x: -1)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}
