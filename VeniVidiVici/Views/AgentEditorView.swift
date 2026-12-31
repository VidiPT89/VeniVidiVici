import SwiftUI

/// Creates or edits an agent: its looks, its speciality, its engine and what it may do in the brain.
struct AgentEditorView: View {
    @State var agent: Agent
    let isNew: Bool

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: AgentStore
    @EnvironmentObject private var navigation: Navigation
    @Environment(\.dismiss) private var dismiss

    @State private var ollamaModels: [String] = []
    @State private var ollamaReachable = true
    @State private var vaultFolders: [String] = []
    @State private var previewMood: SpriteMood = .idle

    private let swatches: [Double] = stride(from: 0.0, to: 1.0, by: 1.0 / 12.0).map { $0 }

    private var canSave: Bool {
        !agent.name.trimmingCharacters(in: .whitespaces).isEmpty
            && !(agent.engine == .ollama && agent.model.isEmpty)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                looks
                    .frame(width: 270)
                Rectangle().fill(Theme.border).frame(width: 1)
                ScrollView {
                    form.padding(24)
                }
                #if DEBUG
                .defaultScrollAnchor(UserDefaults.standard.bool(forKey: "previewBottom") ? .bottom : .top)
                #endif
            }
            Rectangle().fill(Theme.border).frame(height: 1)
            footer
        }
        .frame(width: 860, height: 700)
        .background(Theme.background)
        .task { await loadOptions() }
    }

    // MARK: Looks

    private var looks: some View {
        VStack(spacing: 16) {
            ZStack(alignment: .bottom) {
                AgentStage(hue: agent.hue, height: 190)
                PixelAvatar(agent: agent, mood: previewMood, size: 144)
                    .padding(.bottom, 14)
                    .id("\(agent.species.rawValue)")
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .animation(.spring(response: 0.35, dampingFraction: 0.6), value: agent.species)

            Button {
                randomise()
            } label: {
                Label(settings.t("Surprise me", "Surpreende-me"), systemImage: "dice.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PixelButtonStyle(color: Theme.gold, foreground: Color(nsColor: NSColor(hex: 0x1A1530)), compact: true))

            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: settings.t("Character", "Personagem"))
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(50), spacing: 6), count: 4), spacing: 6) {
                    ForEach(Species.allCases) { species in
                        Button {
                            agent.species = species
                            cheer()
                        } label: {
                            PixelAvatar(species: species, hue: agent.hue, accentHue: agent.accentHue, size: 36, animated: false, showsShadow: false)
                                .frame(width: 50, height: 46)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(agent.species == species ? Theme.accent.opacity(0.18) : Theme.surface)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(agent.species == species ? Theme.accent : Theme.border, lineWidth: agent.species == species ? 2 : 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(speciesName(species))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            swatchRow(title: settings.t("Colour", "Cor"), selection: $agent.hue)
            swatchRow(title: settings.t("Details", "Detalhes"), selection: $agent.accentHue)

            Spacer(minLength: 0)
        }
        .padding(20)
    }

    private func swatchRow(title: String, selection: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: title)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(16), spacing: 4), count: 12), spacing: 4) {
                ForEach(swatches, id: \.self) { hue in
                    let selected = nearestSwatch(to: selection.wrappedValue) == hue
                    Button {
                        selection.wrappedValue = hue
                    } label: {
                        Rectangle()
                            .fill(Theme.agentColor(hue: hue))
                            .frame(width: 16, height: 16)
                            .overlay(Rectangle().strokeBorder(Theme.text, lineWidth: selected ? 2 : 0))
                            .scaleEffect(selected ? 1.2 : 1)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(title) \(Int(hue * 360))°")
                }
            }
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: selection.wrappedValue)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func nearestSwatch(to hue: Double) -> Double {
        swatches.min { abs($0 - hue) < abs($1 - hue) } ?? 0
    }

    // MARK: Form

    private var form: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(isNew ? settings.t("New agent", "Novo agent") : settings.t("Edit agent", "Editar agent"))
                .font(Theme.title(24))
                .foregroundStyle(Theme.text)

            field(settings.t("Name", "Nome")) {
                TextField(settings.t("e.g. Interview Coach", "ex.: Treinador de Entrevistas"), text: $agent.name)
                    .editorField()
            }

            field(settings.t("Speciality", "Especialidade"), hint: settings.t("The one thing this agent does, in a sentence.", "A única coisa que este agent faz, numa frase.")) {
                TextField(settings.t("e.g. Prepares me for interviews", "ex.: Prepara-me para entrevistas"), text: $agent.role)
                    .editorField()
            }

            field(settings.t("Instructions", "Instruções"), hint: settings.t("How it should work, what to deliver, and the tone.", "Como deve trabalhar, o que deve entregar, e o tom.")) {
                TextEditor(text: $agent.instructions)
                    .font(Theme.body(13.5))
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(height: 118)
                    .card(cornerRadius: 10)
            }

            field(settings.t("Engine", "Motor")) {
                VStack(alignment: .leading, spacing: 10) {
                    if EngineKind.available.count > 1 {
                        OptionRow(
                            options: EngineKind.available.map { ($0, $0.displayName, $0 == .claude ? "terminal.fill" : "cpu.fill") },
                            selection: Binding(get: { agent.engine }, set: { setEngine($0) })
                        )
                    }
                    engineDetail
                }
            }

            field(settings.t("Second Brain", "Segundo Cérebro")) {
                VStack(alignment: .leading, spacing: 10) {
                    OptionRow(
                        options: [
                            (BrainAccess.none, settings.t("No access", "Sem acesso"), "lock.fill"),
                            (BrainAccess.read, settings.t("Read only", "Só ler"), "eye.fill"),
                            (BrainAccess.readWrite, settings.t("Read and write", "Ler e gravar"), "pencil"),
                        ],
                        selection: $agent.brainAccess
                    )
                    Text(brainCaption)
                        .font(Theme.body(12))
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)

                    // Folders chosen earlier that are gone from the vault still show, so they can be let go.
                    let gone = vaultFolders.isEmpty ? [] : agent.folders.filter { !vaultFolders.contains($0) }
                    if agent.brainAccess != .none, !vaultFolders.isEmpty {
                        SectionLabel(text: settings.t("Focus folders (none selected = whole brain)", "Pastas de foco (nenhuma escolhida = cérebro todo)"))
                            .padding(.top, 4)
                        FlowLayout(spacing: 6) {
                            ForEach(vaultFolders + gone, id: \.self) { folder in
                                let selected = agent.folders.contains(folder)
                                Button {
                                    if selected {
                                        agent.folders.removeAll { $0 == folder }
                                    } else {
                                        agent.folders.append(folder)
                                    }
                                } label: {
                                    Text(folder + "/")
                                        .strikethrough(gone.contains(folder))
                                        .font(Theme.label(11))
                                        .foregroundStyle(selected ? Theme.onAccent : Theme.text)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .fill(selected ? Theme.accent : Theme.surface)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .strokeBorder(selected ? .clear : Theme.border)
                                        )
                                }
                                .buttonStyle(.plain)
                                .help(gone.contains(folder) ? settings.t("This folder is no longer in your brain. Click to let it go.", "Esta pasta já não está no teu cérebro. Clica para a largar.") : "")
                            }
                        }
                        .animation(.easeOut(duration: 0.12), value: agent.folders)
                    }
                }
            }

            field(settings.t("Routine", "Rotina"), hint: settings.t("Something it does by itself, on the days you choose.", "Algo que faz sozinho, nos dias que escolheres.")) {
                routineEditor
            }
        }
    }

    private var routine: Binding<Routine> {
        Binding(get: { agent.routine ?? Routine() }, set: { agent.routine = $0 })
    }

    private var routineEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Toggle(settings.t("On", "Ligada"), isOn: routine.enabled)
                    .toggleStyle(.switch)
                    .font(Theme.body(12.5, weight: .semibold))
                if routine.wrappedValue.enabled {
                    Text(settings.t("at", "às")).font(Theme.body(12.5)).foregroundStyle(Theme.muted)
                    Picker(settings.t("Hour", "Hora"), selection: routine.hour) {
                        ForEach(0..<24, id: \.self) { Text(String(format: "%02d", $0)).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 66)
                    Text(":").font(Theme.body(13, weight: .bold)).foregroundStyle(Theme.muted)
                    Picker(settings.t("Minute", "Minuto"), selection: routine.minute) {
                        ForEach(Array(stride(from: 0, to: 60, by: 5)), id: \.self) { Text(String(format: "%02d", $0)).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 66)
                }
            }
            if routine.wrappedValue.enabled {
                weekdayRow
                TextEditor(text: routine.prompt)
                    .font(Theme.body(13.5))
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(height: 70)
                    .card(cornerRadius: 10)
                    .accessibilityLabel(settings.t("What to do on those days", "O que fazer nesses dias"))
                Text(settings.t(
                    "Write what it should do. It runs in a conversation of its own, on the days chosen, at that time or as soon as you open the app later that day. The app has to be running; the window can be closed.",
                    "Escreve o que deve fazer. Corre numa conversa própria, nos dias escolhidos, a essa hora ou logo que abras a app mais tarde nesse dia. A app tem de estar a correr; a janela pode estar fechada."
                ))
                .font(Theme.body(12))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .animation(.easeOut(duration: 0.15), value: routine.wrappedValue.enabled)
    }

    /// The days the routine runs on, starting on the first day of the week of the chosen language.
    private var weekdayRow: some View {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = settings.language.locale
        let first = settings.language == .pt ? 2 : 1
        let days = (0..<7).map { (first - 1 + $0) % 7 + 1 }
        let chosen = Set(routine.wrappedValue.weekdays ?? Array(1...7))
        return HStack(spacing: 5) {
            ForEach(days, id: \.self) { day in
                let selected = chosen.contains(day)
                Button {
                    var next = chosen
                    if selected { next.remove(day) } else { next.insert(day) }
                    // A routine with no day left would never run: the last day stays.
                    guard !next.isEmpty else { return }
                    routine.wrappedValue.weekdays = next.count == 7 ? nil : next.sorted()
                } label: {
                    // Portuguese has no short names of its own here: the first three letters do.
                    Text(String(calendar.standaloneWeekdaySymbols[day - 1].prefix(3)))
                        .font(Theme.label(10.5))
                        .foregroundStyle(selected ? Theme.onAccent : Theme.text)
                        .frame(width: 40, height: 26)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(selected ? Theme.accent : Theme.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(selected ? .clear : Theme.border)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(calendar.standaloneWeekdaySymbols[day - 1])
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    @ViewBuilder
    private var engineDetail: some View {
        switch agent.engine {
        case .claude:
            HStack(spacing: 10) {
                Text(settings.t("Model", "Modelo")).font(Theme.body(12.5)).foregroundStyle(Theme.muted)
                Picker("", selection: $agent.model) {
                    ForEach(ClaudeEngine.models, id: \.id) { model in
                        Text(model.id.isEmpty ? settings.t("Default", "Predefinido") : model.label).tag(model.id)
                    }
                }
                .labelsHidden()
                .frame(width: 170)
                if settings.engineConfig.claudePath == nil {
                    Label(settings.t("Claude Code not found", "Claude Code não encontrado"), systemImage: "exclamationmark.triangle.fill")
                        .font(Theme.body(12))
                        .foregroundStyle(Theme.gold)
                }
            }
        case .ollama:
            if !ollamaReachable {
                Label(
                    settings.t("Ollama is not running. Start it and choose Ollama again.", "O Ollama não está a correr. Inicia-o e volta a escolher Ollama."),
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(Theme.body(12))
                .foregroundStyle(Theme.gold)
            } else if ollamaModels.isEmpty {
                Text(settings.t("No models installed in Ollama.", "Não há modelos instalados no Ollama."))
                    .font(Theme.body(12))
                    .foregroundStyle(Theme.muted)
            } else {
                HStack(spacing: 10) {
                    Text(settings.t("Model", "Modelo")).font(Theme.body(12.5)).foregroundStyle(Theme.muted)
                    Picker("", selection: $agent.model) {
                        ForEach(ollamaModels, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 220)
                }
            }
        }
    }

    private var brainCaption: String {
        switch (agent.brainAccess, agent.engine) {
        case (.none, _):
            return settings.t("This agent knows nothing about your notes.", "Este agent não sabe nada das tuas notas.")
        case (.read, .claude):
            return settings.t("Searches and reads your notes before answering. Cannot change anything.", "Procura e lê as tuas notas antes de responder. Não pode alterar nada.")
        case (.read, .ollama):
            return settings.t("The app finds the notes that match each question and hands them to the model. Cannot change anything.", "A app encontra as notas que batem com cada pergunta e entrega-as ao modelo. Não pode alterar nada.")
        case (.readWrite, .claude):
            return settings.t("Also creates and updates notes, following your vault's rules. It never deletes, moves or sends anything.", "Também cria e atualiza notas, seguindo as regras do teu cérebro. Nunca apaga, move ou envia nada.")
        case (.readWrite, .ollama):
            return settings.t("Reads like above. Writing is in your hands: each answer gets a Save to brain button that files it in inbox/.", "Lê como acima. Gravar fica nas tuas mãos: cada resposta ganha um botão Guardar no cérebro, que a arquiva em inbox/.")
        }
    }

    private func field<Content: View>(_ title: String, hint: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                SectionLabel(text: title)
                if let hint {
                    Text(hint).font(Theme.body(11.5)).foregroundStyle(Theme.muted.opacity(0.8))
                }
            }
            content()
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 10) {
            if !isNew {
                Button(role: .destructive) {
                    navigation.deleting = agent
                    dismiss()
                } label: {
                    Label(settings.t("Delete", "Apagar"), systemImage: "trash")
                }
                .buttonStyle(SoftButtonStyle(tint: Theme.danger))
            }
            Spacer()
            Button(settings.t("Cancel", "Cancelar")) { dismiss() }
                .buttonStyle(SoftButtonStyle())
                .keyboardShortcut(.cancelAction)
            Button {
                var saved = agent
                if let routine = saved.routine, routine.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    // A routine with nothing to do is the same as no routine.
                    saved.routine = nil
                }
                saved.name = saved.name.trimmingCharacters(in: .whitespaces)
                saved.role = saved.role.trimmingCharacters(in: .whitespaces)
                store.save(saved)
                if isNew { navigation.selectedAgentID = saved.id }
                dismiss()
            } label: {
                Text(isNew ? settings.t("Hire agent", "Contratar agent") : settings.t("Save", "Guardar"))
            }
            .buttonStyle(PixelButtonStyle(compact: true))
            .keyboardShortcut(.defaultAction)
            .disabled(!canSave)
            .opacity(canSave ? 1 : 0.45)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Theme.sidebar)
    }

    // MARK: Behaviour

    private func randomise() {
        agent.species = Species.allCases.filter { $0 != agent.species }.randomElement() ?? .blob
        agent.hue = swatches.randomElement() ?? 0
        agent.accentHue = swatches.filter { abs($0 - agent.hue) > 0.2 }.randomElement() ?? 0.5
        cheer()
    }

    private func cheer() {
        previewMood = .happy
        Task {
            try? await Task.sleep(for: .seconds(0.9))
            previewMood = .idle
        }
    }

    private func setEngine(_ engine: EngineKind) {
        guard engine != agent.engine else { return }
        agent.engine = engine
        agent.model = engine == .ollama ? (ollamaModels.first ?? "") : ""
        // Ollama may have been started since this window opened.
        if engine == .ollama, ollamaModels.isEmpty { Task { await loadModels() } }
    }

    private func loadOptions() async {
        // An agent made for an engine this copy of the app cannot use is moved to one it can.
        if !EngineKind.available.contains(agent.engine) { setEngine(.preferred) }
        if settings.vaultExists {
            let path = settings.vaultPath
            vaultFolders = await Task.detached { BrainVault.topLevelFolders(vaultPath: path) }.value
        }
        await loadModels()
    }

    private func loadModels() async {
        do {
            ollamaModels = try await OllamaEngine.installedModels(at: settings.ollamaURL)
            ollamaReachable = true
            if agent.engine == .ollama, agent.model.isEmpty { agent.model = ollamaModels.first ?? "" }
        } catch {
            ollamaReachable = false
        }
    }

    private func speciesName(_ species: Species) -> String {
        switch species {
        case .blob: return settings.t("Blob", "Gota")
        case .robot: return settings.t("Robot", "Robô")
        case .ghost: return settings.t("Ghost", "Fantasma")
        case .cat: return settings.t("Cat", "Gato")
        case .alien: return settings.t("Alien", "Extraterrestre")
        case .mushroom: return settings.t("Mushroom", "Cogumelo")
        case .wizard: return settings.t("Wizard", "Feiticeiro")
        case .frog: return settings.t("Frog", "Sapo")
        case .octopus: return settings.t("Octopus", "Polvo")
        case .bear: return settings.t("Bear", "Urso")
        case .penguin: return settings.t("Penguin", "Pinguim")
        case .bunny: return settings.t("Bunny", "Coelho")
        }
    }
}

private extension View {
    func editorField() -> some View {
        textFieldStyle(.plain)
            .font(Theme.body(14))
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .card(cornerRadius: 10)
    }
}

/// A row of mutually exclusive choices.
struct OptionRow<Value: Hashable>: View {
    let options: [(Value, String, String)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 6) {
            ForEach(options, id: \.0) { option in
                let selected = option.0 == selection
                Button {
                    selection = option.0
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: option.2).font(.system(size: 11, weight: .bold))
                        Text(option.1).font(Theme.body(12.5, weight: .semibold))
                    }
                    .foregroundStyle(selected ? Theme.onAccent : Theme.text)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(selected ? Theme.accent : Theme.surface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(selected ? .clear : Theme.border)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .animation(.easeOut(duration: 0.14), value: selection)
    }
}

/// Lays children out in rows, wrapping when a row is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = arrange(subviews: subviews, width: width)
        return CGSize(width: proposal.width ?? rows.width, height: rows.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let arrangement = arrange(subviews: subviews, width: bounds.width)
        for (index, point) in arrangement.points.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }

    private func arrange(subviews: Subviews, width: CGFloat) -> (points: [CGPoint], width: CGFloat, height: CGFloat) {
        var points: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return (points, widest, y + rowHeight)
    }
}
