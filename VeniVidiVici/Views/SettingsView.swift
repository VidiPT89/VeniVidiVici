import AppKit
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var ollamaStatus: OllamaStatus = .checking
    @State private var embeddingModels: [String] = []
    @State private var createFailed = false
    @State private var shortcutFailed = false
    @State private var checkingUpdate = false
    @State private var update: UpdateCheck.Outcome?

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

    private enum OllamaStatus: Equatable {
        case checking, offline
        case online(Int)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(settings.t("Settings", "Definições"))
                    .font(Theme.title(22))
                    .foregroundStyle(Theme.text)
                Spacer()
                Button(settings.t("Done", "Concluído")) { dismiss() }
                    .buttonStyle(PixelButtonStyle(compact: true))
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 14)

            Rectangle().fill(Theme.border).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    section(settings.t("Language", "Idioma"), symbol: "globe") {
                        OptionRow(
                            options: AppLanguage.allCases.map { ($0, $0.label, $0 == .en ? "e.square.fill" : "p.square.fill") },
                            selection: $settings.language
                        )
                    }

                    section(settings.t("Appearance", "Aparência"), symbol: "circle.lefthalf.filled") {
                        OptionRow(
                            options: [
                                (AppAppearance.system, settings.t("System", "Sistema"), "laptopcomputer"),
                                (AppAppearance.light, settings.t("Light", "Claro"), "sun.max.fill"),
                                (AppAppearance.dark, settings.t("Dark", "Escuro"), "moon.fill"),
                            ],
                            selection: $settings.appearance
                        )
                    }

                    section(settings.t("In the background", "Em segundo plano"), symbol: "menubar.rectangle") {
                        VStack(alignment: .leading, spacing: 6) {
                            Toggle(settings.t("Show the squad in the menu bar", "Mostrar o esquadrão na barra de menus"), isOn: $settings.menuBarIcon)
                                .toggleStyle(.switch)
                                .font(Theme.body(13, weight: .semibold))
                                .foregroundStyle(Theme.text)
                            Toggle(settings.t("Open VeniVidiVici at login", "Abrir o VeniVidiVici ao iniciar sessão"), isOn: Binding(
                                get: { settings.opensAtLogin },
                                set: { settings.setOpensAtLogin($0) }
                            ))
                            .toggleStyle(.switch)
                            .font(Theme.body(13, weight: .semibold))
                            .foregroundStyle(Theme.text)
                            Toggle(settings.t("Notify me when an agent answers in the background", "Avisar-me quando um agent responder em segundo plano"), isOn: Binding(
                                get: { settings.notifications },
                                set: { settings.setNotifications($0) }
                            ))
                            .toggleStyle(.switch)
                            .font(Theme.body(13, weight: .semibold))
                            .foregroundStyle(Theme.text)
                            if settings.notificationsDenied {
                                Text(settings.t(
                                    "macOS is not letting VeniVidiVici notify you. Allow it in System Settings, Notifications.",
                                    "O macOS não está a deixar o VeniVidiVici avisar-te. Autoriza em Definições do Sistema, Notificações."
                                ))
                                .font(Theme.body(12))
                                .foregroundStyle(Theme.danger)
                                .fixedSize(horizontal: false, vertical: true)
                            }
                            Toggle(settings.t("Bring the app to the front with \(GlobalShortcut.label)", "Trazer a app para a frente com \(GlobalShortcut.label)"), isOn: Binding(
                                get: { settings.globalShortcut },
                                set: { wanted in
                                    shortcutFailed = !GlobalShortcut.set(enabled: wanted)
                                    settings.globalShortcut = wanted && !shortcutFailed
                                }
                            ))
                            .toggleStyle(.switch)
                            .font(Theme.body(13, weight: .semibold))
                            .foregroundStyle(Theme.text)
                            if shortcutFailed {
                                Text(settings.t("Another app is already using that shortcut.", "Outra app já está a usar esse atalho."))
                                    .font(Theme.body(12))
                                    .foregroundStyle(Theme.danger)
                            }
                            Text(settings.loginItemFailed
                                ? settings.t(
                                    "macOS did not apply the change. Move the app to the Applications folder and try again, or allow it in System Settings, General, Login Items.",
                                    "O macOS não aplicou a alteração. Move a app para a pasta Aplicações e tenta de novo, ou autoriza em Definições do Sistema, Geral, Itens de início de sessão."
                                )
                                : settings.t(
                                    "Routines keep running with the window closed, as long as the app has not been quit. Opening at login means they do not depend on you opening it.",
                                    "As rotinas continuam a correr com a janela fechada, desde que não saias da app. Abrir ao iniciar sessão faz com que não dependam de a abrires."
                                ))
                            .font(Theme.body(12))
                            .foregroundStyle(settings.loginItemFailed ? Theme.danger : Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    section(settings.t("Second Brain", "Segundo Cérebro"), symbol: "brain.fill") {
                        VStack(alignment: .leading, spacing: 9) {
                            HStack(spacing: 8) {
                                Text(settings.vaultPath.isEmpty ? settings.t("No folder chosen", "Nenhuma pasta escolhida") : settings.vaultPath)
                                    .font(Theme.label(11.5))
                                    .foregroundStyle(Theme.text)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 9)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .card(cornerRadius: 9)
                                Button(settings.t("Choose…", "Escolher…")) { BrainFolder.choose(settings: settings) }
                                    .buttonStyle(SoftButtonStyle())
                            }
                            if settings.vaultPath.isEmpty {
                                Text(settings.t(
                                    "A Second Brain is just a folder of Markdown notes. Without one, agents answer from what they know and from what you attach.",
                                    "Um Segundo Cérebro é só uma pasta com notas em Markdown. Sem ela, os agents respondem com o que sabem e com o que anexares."
                                ))
                                .font(Theme.body(12))
                                .foregroundStyle(Theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                                Button {
                                    createFailed = !BrainFolder.create(settings: settings)
                                } label: {
                                    Label(settings.t("Create one for me…", "Criar um por mim…"), systemImage: "sparkles")
                                }
                                .buttonStyle(SoftButtonStyle())
                                if createFailed {
                                    status(ok: false, okText: "", badText: settings.t("Could not create the folder there.", "Não foi possível criar a pasta aí."))
                                }
                            } else {
                                status(
                                    ok: settings.vaultExists,
                                    okText: settings.t("Folder found. Agents with access work inside it.", "Pasta encontrada. Os agents com acesso trabalham dentro dela."),
                                    badText: settings.t("Folder not found. Agents work without your notes.", "Pasta não encontrada. Os agents trabalham sem as tuas notas.")
                                )
                                Button(settings.t("Use without notes", "Usar sem notas")) {
                                    settings.vaultPath = ""
                                    settings.withoutNotes = true
                                }
                                .buttonStyle(.plain)
                                .font(Theme.label(10.5))
                                .foregroundStyle(Theme.accent)
                            }
                        }
                    }

                    section(settings.t("Engines", "Motores"), symbol: "cpu.fill") {
                        VStack(alignment: .leading, spacing: 14) {
                            if EngineKind.available.contains(.claude) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Claude Code").font(Theme.body(13.5, weight: .bold)).foregroundStyle(Theme.text)
                                    status(
                                        ok: settings.engineConfig.claudePath != nil,
                                        okText: settings.engineConfig.claudePath ?? "",
                                        badText: settings.t("Not found. Install Claude Code and sign in from the Terminal.", "Não encontrado. Instala o Claude Code e inicia sessão no Terminal.")
                                    )
                                }
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Ollama").font(Theme.body(13.5, weight: .bold)).foregroundStyle(Theme.text)
                                HStack(spacing: 8) {
                                    TextField("http://localhost:11434", text: $settings.ollamaURL)
                                        .textFieldStyle(.plain)
                                        .font(Theme.label(11.5))
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 9)
                                        .card(cornerRadius: 9)
                                    Button(settings.t("Check", "Verificar")) {
                                        Task { await checkOllama() }
                                    }
                                    .buttonStyle(SoftButtonStyle())
                                }
                                switch ollamaStatus {
                                case .checking:
                                    Text(settings.t("Checking…", "A verificar…")).font(Theme.body(12)).foregroundStyle(Theme.muted)
                                case .offline:
                                    status(ok: false, okText: "", badText: settings.t("Not answering. Start Ollama to use local models.", "Sem resposta. Inicia o Ollama para usar modelos locais."))
                                case .online(let count):
                                    status(
                                        ok: count > 0,
                                        okText: count == 1
                                            ? settings.t("Running, 1 model available.", "A correr, 1 modelo disponível.")
                                            : settings.t("Running, \(count) models available.", "A correr, \(count) modelos disponíveis."),
                                        badText: settings.t("Running, but with no model. Pull one to use local models.", "A correr, mas sem modelos. Instala um para usar modelos locais.")
                                    )
                                    meaning
                                }
                            }
                        }
                    }

                    section(settings.t("About", "Sobre"), symbol: "info.circle.fill") {
                        HStack(alignment: .top, spacing: 14) {
                            AppLogo(size: 72)
                            VStack(alignment: .leading, spacing: 7) {
                                Text("VeniVidiVici \(version)")
                                    .font(Theme.body(13.5, weight: .bold))
                                    .foregroundStyle(Theme.text)
                                Text(settings.t("Developed by \(Credits.developer)", "Desenvolvido por \(Credits.developer)"))
                                    .font(Theme.body(13))
                                    .foregroundStyle(Theme.muted)
                                HStack(spacing: 18) {
                                    CreditLink(label: Credits.siteLabel, symbol: "globe", url: Credits.site)
                                    CreditLink(label: Credits.githubLabel, symbol: "chevron.left.forwardslash.chevron.right", url: Credits.github)
                                }
                                // The App Store brings its own updates.
                                if !Sandbox.on {
                                    HStack(spacing: 10) {
                                        Button(settings.t("Check for updates", "Procurar atualizações")) {
                                            checkingUpdate = true
                                            Task {
                                                update = await UpdateCheck.run(current: version)
                                                checkingUpdate = false
                                            }
                                        }
                                        .buttonStyle(SoftButtonStyle())
                                        .disabled(checkingUpdate)
                                        switch update {
                                        case .upToDate:
                                            Text(settings.t("You have the latest version.", "Tens a versão mais recente."))
                                                .font(Theme.body(12)).foregroundStyle(Theme.muted)
                                        case .newer(let found):
                                            Link(settings.t("Version \(found) is out", "Saiu a versão \(found)"), destination: UpdateCheck.page)
                                                .font(Theme.body(12, weight: .semibold))
                                        case .failed:
                                            Text(settings.t("Could not reach GitHub.", "Não foi possível chegar ao GitHub."))
                                                .font(Theme.body(12)).foregroundStyle(Theme.gold)
                                        case nil:
                                            EmptyView()
                                        }
                                    }
                                    .padding(.top, 2)
                                }
                            }
                        }
                    }
                }
                .padding(24)
            }
            #if DEBUG
            .defaultScrollAnchor(UserDefaults.standard.bool(forKey: "previewBottom") ? .bottom : .top)
            #endif
        }
        .frame(width: 560, height: 680)
        .background(Theme.background)
        .task { await checkOllama() }
    }

    private func section<Content: View>(_ title: String, symbol: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.accent)
                SectionLabel(text: title)
            }
            content()
        }
    }

    private func status(ok: Bool, okText: String, badText: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(ok ? Theme.mint : Theme.gold)
            Text(ok ? okText : badText)
                .foregroundStyle(Theme.muted)
                .lineLimit(2)
                .truncationMode(.middle)
        }
        .font(Theme.body(12))
    }

    /// Which model finds notes by meaning for the local agents, or how to get one.
    @ViewBuilder private var meaning: some View {
        if let inUse = OllamaEngine.embeddingModel(among: embeddingModels, chosen: settings.embeddingModel) {
            HStack(spacing: 8) {
                Text(settings.t("Finds notes by meaning with", "Encontra notas pelo sentido com"))
                    .font(Theme.body(12))
                    .foregroundStyle(Theme.muted)
                Picker("", selection: $settings.embeddingModel) {
                    Text(settings.t("Automatic", "Automático")).tag("")
                    ForEach(embeddingModels, id: \.self) { Text($0).tag($0) }
                    // A model chosen earlier and since removed still shows, so the choice can be seen and changed.
                    if !settings.embeddingModel.isEmpty, !embeddingModels.contains(settings.embeddingModel) {
                        Text(settings.embeddingModel).tag(settings.embeddingModel)
                    }
                }
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel(settings.t("Model that finds notes by meaning", "Modelo que encontra notas pelo sentido"))
            }
            if settings.embeddingModel != inUse {
                Text(settings.t("In use: \(inUse)", "Em uso: \(inUse)"))
                    .font(Theme.label(11))
                    .foregroundStyle(Theme.muted)
            }
            if !inUse.lowercased().contains(OllamaEngine.manyLanguages) {
                Text(embeddingModels.contains { $0.lowercased().contains(OllamaEngine.manyLanguages) }
                    ? settings.t(
                        "For notes that are not in English, bge-m3 finds the right one far more often.",
                        "Para notas que não estão em inglês, o bge-m3 encontra a certa muito mais vezes."
                    )
                    : settings.t(
                        "For notes that are not in English, bge-m3 finds the right one far more often: ollama pull bge-m3",
                        "Para notas que não estão em inglês, o bge-m3 encontra a certa muito mais vezes: ollama pull bge-m3"
                    ))
                .font(Theme.body(12))
                .foregroundStyle(Theme.muted)
                .textSelection(.enabled)
            }
        } else {
            Text(settings.t(
                "Local agents find notes by shared words. To find them by meaning: ollama pull bge-m3",
                "Os agents locais encontram notas por palavras em comum. Para as encontrarem pelo sentido: ollama pull bge-m3"
            ))
            .font(Theme.body(12))
            .foregroundStyle(Theme.muted)
            .textSelection(.enabled)
        }
    }

    private func checkOllama() async {
        ollamaStatus = .checking
        do {
            let models = try await OllamaEngine.models(at: settings.ollamaURL)
            embeddingModels = models.embedding
            ollamaStatus = .online(models.chat.count)
        } catch {
            ollamaStatus = .offline
        }
    }
}
