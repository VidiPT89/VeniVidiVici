import SwiftUI

/// Home: every agent on its little stage, plus ideas for new specialists.
struct SquadView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: AgentStore
    @EnvironmentObject private var navigation: Navigation
    @State private var appeared = false
    @State private var importNote: String?

    private let columns = [GridItem(.adaptive(minimum: 230, maximum: 320), spacing: 18)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                header

                if store.agents.isEmpty {
                    emptyState
                } else {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                        ForEach(Array(store.agents.enumerated()), id: \.element.id) { index, agent in
                            AgentCard(agent: agent)
                                .staggered(index: index, appeared: appeared)
                        }
                        NewAgentCard()
                            .staggered(index: store.agents.count, appeared: appeared)
                    }
                }

                templates
            }
            .padding(.horizontal, 34)
            .padding(.top, 50)
            .padding(.bottom, 34)
            .frame(maxWidth: 1180, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            withAnimation { appeared = true }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: settings.t("Veni, vidi, vici", "Veni, vidi, vici"))
            Text(settings.t("Your squad", "O teu esquadrão"))
                .font(Theme.title(34))
                .foregroundStyle(Theme.text)
            Text(settings.t(
                "Each agent does one very specific thing, and knows your Second Brain as well as you let it.",
                "Cada agent faz uma coisa muito específica, e conhece o teu Segundo Cérebro até onde tu deixares."
            ))
            .font(Theme.body(14.5))
            .foregroundStyle(Theme.muted)

            if !settings.vaultExists {
                Button {
                    navigation.showingSettings = true
                } label: {
                    Label(
                        settings.t("Second Brain folder not found. Choose it in Settings.", "Pasta do Segundo Cérebro não encontrada. Escolhe-a nas Definições."),
                        systemImage: "exclamationmark.triangle.fill"
                    )
                }
                .buttonStyle(SoftButtonStyle(tint: Theme.gold))
                .padding(.top, 8)
            }

            HStack(spacing: 10) {
                Button {
                    guard let added = AgentFiles.importAgents(store: store, settings: settings) else { return }
                    importNote = added == 0
                        ? settings.t("That file is not an agent.", "Esse ficheiro não é um agent.")
                        : nil
                } label: {
                    Label(settings.t("Import agent…", "Importar agent…"), systemImage: "square.and.arrow.down")
                }
                .buttonStyle(SoftButtonStyle())
                if let importNote {
                    Text(importNote)
                        .font(Theme.body(12))
                        .foregroundStyle(Theme.gold)
                }
            }
            .padding(.top, 8)
        }
    }

    private var emptyState: some View {
        HStack(spacing: 26) {
            HStack(alignment: .bottom, spacing: 4) {
                PixelAvatar(species: .robot, hue: 0.54, accentHue: 0.08, mood: .happy, size: 80)
                PixelAvatar(species: .cat, hue: 0.07, accentHue: 0.93, size: 64)
                PixelAvatar(species: .ghost, hue: 0.60, accentHue: 0.45, size: 64)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(settings.t("Nobody here yet", "Ainda não há ninguém"))
                    .font(Theme.title(21))
                    .foregroundStyle(Theme.text)
                Text(settings.t(
                    "Create your first agent from scratch, or pick one of the specialists below.",
                    "Cria o teu primeiro agent de raiz, ou escolhe um dos especialistas aqui em baixo."
                ))
                .font(Theme.body(14))
                .foregroundStyle(Theme.muted)
                Button {
                    navigation.startNewAgent()
                } label: {
                    Label(settings.t("Create an agent", "Criar um agent"), systemImage: "plus")
                }
                .buttonStyle(PixelButtonStyle())
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .padding(26)
        .card(cornerRadius: 20)
        .staggered(index: 0, appeared: appeared)
    }

    private var templates: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: settings.t("Specialists ready to hire", "Especialistas prontos a contratar"))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250, maximum: 380), spacing: 12)], alignment: .leading, spacing: 12) {
                ForEach(Array(AgentTemplate.all.enumerated()), id: \.element.id) { index, template in
                    TemplateCard(template: template)
                        .staggered(index: index + store.agents.count + 1, appeared: appeared)
                }
            }
        }
    }
}

private struct StaggeredAppearance: ViewModifier {
    let index: Int
    let appeared: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared || reduceMotion ? 0 : 18)
            .animation(
                reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.78).delay(Double(min(index, 14)) * 0.045),
                value: appeared
            )
    }
}

extension View {
    func staggered(index: Int, appeared: Bool) -> some View {
        modifier(StaggeredAppearance(index: index, appeared: appeared))
    }
}

/// The patch of pixel ground an agent stands on.
struct AgentStage: View {
    let hue: Double
    var height: CGFloat = 132

    var body: some View {
        let color = Theme.agentColor(hue: hue)
        ZStack(alignment: .bottom) {
            LinearGradient(
                colors: [color.opacity(0.30), color.opacity(0.10)],
                startPoint: .top,
                endPoint: .bottom
            )
            Canvas { context, size in
                let step: CGFloat = 12
                var x: CGFloat = 0
                var column = 0
                while x < size.width {
                    let tall = column % 3 == 0
                    context.fill(
                        Path(CGRect(x: x, y: size.height - (tall ? 18 : 12), width: step, height: tall ? 18 : 12)),
                        with: .color(color.opacity(column % 2 == 0 ? 0.34 : 0.24))
                    )
                    x += step
                    column += 1
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

private struct AgentCard: View {
    let agent: Agent
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: AgentStore
    @EnvironmentObject private var navigation: Navigation
    @State private var hovering = false

    var body: some View {
        Button {
            navigation.selectedAgentID = agent.id
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .bottom) {
                    AgentStage(hue: agent.hue)
                    PixelAvatar(
                        agent: agent,
                        mood: hovering && !store.isRunning(agent.id) ? .happy : store.mood(for: agent.id),
                        size: 96
                    )
                    .padding(.bottom, 12)
                }
                .overlay(alignment: .topTrailing) {
                    if store.isRunning(agent.id) {
                        Chip(text: settings.t("working", "a trabalhar"), symbol: "bolt.fill", tint: Theme.mint)
                            .padding(10)
                    } else if store.unread.contains(agent.id) {
                        Chip(text: settings.t("new reply", "resposta nova"), symbol: "sparkles", tint: Theme.gold)
                            .padding(10)
                    } else if agent.routine?.isReady == true, let routine = agent.routine {
                        Chip(text: String(format: "%02d:%02d", routine.hour, routine.minute), symbol: "alarm.fill", tint: Theme.accent)
                            .padding(10)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(agent.name)
                        .font(Theme.title(17))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Text(agent.role.isEmpty ? settings.t("No speciality yet", "Ainda sem especialidade") : agent.role)
                        .font(Theme.body(12.5))
                        .foregroundStyle(Theme.muted)
                        .lineLimit(2, reservesSpace: true)
                        .multilineTextAlignment(.leading)
                    AgentBadges(agent: agent)
                        .padding(.top, 4)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .card(cornerRadius: 16)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(hovering ? Theme.agentColor(hue: agent.hue).opacity(0.8) : Theme.border, lineWidth: hovering ? 1.5 : 1)
            )
            .shadow(color: .black.opacity(hovering ? 0.20 : 0.06), radius: hovering ? 18 : 6, y: hovering ? 10 : 3)
            .offset(y: hovering ? -4 : 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: hovering)
        .contextMenu { AgentMenu(agent: agent) }
    }
}

struct AgentBadges: View {
    let agent: Agent
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        HStack(spacing: 5) {
            Chip(text: agent.engine.displayName, symbol: agent.engine == .claude ? "terminal.fill" : "cpu.fill", tint: Theme.accent)
            switch agent.brainAccess {
            case .none:
                Chip(text: settings.t("No brain", "Sem cérebro"), symbol: "brain", tint: Theme.muted)
            case .read:
                Chip(text: settings.t("Reads", "Lê"), symbol: "brain.fill", tint: Theme.mint)
            case .readWrite:
                Chip(text: settings.t("Reads + writes", "Lê + grava"), symbol: "brain.fill", tint: Theme.pink)
            }
        }
    }
}

private struct NewAgentCard: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var navigation: Navigation
    @State private var hovering = false

    var body: some View {
        Button {
            navigation.startNewAgent()
        } label: {
            VStack(spacing: 10) {
                Image(systemName: "plus")
                    .font(.system(size: 24, weight: .heavy))
                    .rotationEffect(.degrees(hovering ? 90 : 0))
                Text(settings.t("New agent", "Novo agent"))
                    .font(Theme.body(14, weight: .bold))
            }
            .foregroundStyle(hovering ? Theme.accent : Theme.muted)
            .frame(maxWidth: .infinity, minHeight: 236)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Theme.accent.opacity(hovering ? 0.08 : 0))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(hovering ? Theme.accent : Theme.border, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: hovering)
    }
}

private struct TemplateCard: View {
    let template: AgentTemplate
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var navigation: Navigation
    @State private var hovering = false

    var body: some View {
        Button {
            let path = settings.vaultExists ? settings.vaultPath : nil
            let language = settings.language
            Task {
                let folders = await Task.detached { path.map { BrainVault.topLevelFolders(vaultPath: $0) } ?? [] }.value
                navigation.editing = template.makeAgent(language: language, existingFolders: folders)
            }
        } label: {
            HStack(spacing: 12) {
                PixelAvatar(
                    species: template.species,
                    hue: template.hue,
                    accentHue: template.accentHue,
                    mood: hovering ? .happy : .idle,
                    size: 48,
                    animated: hovering,
                    showsShadow: false
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(settings.language == .pt ? template.name.pt : template.name.en)
                        .font(Theme.body(13.5, weight: .bold))
                        .foregroundStyle(Theme.text)
                    Text(settings.language == .pt ? template.role.pt : template.role.en)
                        .font(Theme.body(11.5))
                        .foregroundStyle(Theme.muted)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 17))
                    .foregroundStyle(hovering ? Theme.accent : Theme.border)
            }
            .padding(12)
            .card(cornerRadius: 13, raised: hovering)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}
