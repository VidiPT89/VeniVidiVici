import AppKit
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var ollamaStatus: OllamaStatus = .checking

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
                            Text(settings.loginItemFailed
                                ? settings.t(
                                    "macOS did not accept the change. Move the app to the Applications folder and try again, or change it in System Settings, General, Login Items.",
                                    "O macOS não aceitou a alteração. Move a app para a pasta Aplicações e tenta de novo, ou altera em Definições do Sistema, Geral, Itens de início de sessão."
                                )
                                : settings.t(
                                    "Daily routines keep running with the window closed, as long as the app has not been quit. Opening at login means they do not depend on you opening it.",
                                    "As rotinas diárias continuam a correr com a janela fechada, desde que não saias da app. Abrir ao iniciar sessão faz com que não dependam de a abrires."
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
                                Button(settings.t("Choose…", "Escolher…"), action: chooseVault)
                                    .buttonStyle(SoftButtonStyle())
                            }
                            status(
                                ok: settings.vaultExists,
                                okText: settings.t("Folder found. Agents with access work inside it.", "Pasta encontrada. Os agents com acesso trabalham dentro dela."),
                                badText: settings.t("Folder not found. Agents work without your notes.", "Pasta não encontrada. Os agents trabalham sem as tuas notas.")
                            )
                        }
                    }

                    section(settings.t("Engines", "Motores"), symbol: "cpu.fill") {
                        VStack(alignment: .leading, spacing: 14) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Claude Code").font(Theme.body(13.5, weight: .bold)).foregroundStyle(Theme.text)
                                status(
                                    ok: settings.engineConfig.claudePath != nil,
                                    okText: settings.engineConfig.claudePath ?? "",
                                    badText: settings.t("Not found. Install Claude Code and sign in from the Terminal.", "Não encontrado. Instala o Claude Code e inicia sessão no Terminal.")
                                )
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
                                    status(ok: true, okText: settings.t("Running, \(count) models available.", "A correr, \(count) modelos disponíveis."), badText: "")
                                }
                            }
                        }
                    }

                    section(settings.t("About", "Sobre"), symbol: "info.circle.fill") {
                        HStack(alignment: .top, spacing: 14) {
                            AppLogo(size: 72)
                            VStack(alignment: .leading, spacing: 7) {
                                Text("VeniVidiVici \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
                                    .font(Theme.body(13.5, weight: .bold))
                                    .foregroundStyle(Theme.text)
                                Text("Developed by \(Credits.developer)")
                                    .font(Theme.body(13))
                                    .foregroundStyle(Theme.muted)
                                HStack(spacing: 18) {
                                    CreditLink(label: Credits.siteLabel, symbol: "globe", url: Credits.site)
                                    CreditLink(label: Credits.githubLabel, symbol: "chevron.left.forwardslash.chevron.right", url: Credits.github)
                                }
                            }
                        }
                    }
                }
                .padding(24)
            }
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

    private func chooseVault() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = settings.t("Choose", "Escolher")
        if !settings.vaultPath.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: settings.vaultPath)
        }
        if panel.runModal() == .OK, let url = panel.url {
            settings.vaultPath = url.path
        }
    }

    private func checkOllama() async {
        ollamaStatus = .checking
        do {
            let models = try await OllamaEngine.installedModels(at: settings.ollamaURL)
            ollamaStatus = .online(models.count)
        } catch {
            ollamaStatus = .offline
        }
    }
}
