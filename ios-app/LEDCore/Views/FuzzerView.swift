import SwiftUI

struct FuzzerView: View {
    let model: AppModel
    @State private var noting: Reaction.ID?

    private var lab: LabModel { model.lab }
    private var isIdle: Bool { lab.phase == .idle }

    var body: some View {
        @Bindable var lab = model.lab
        List {
            Group {
                if !isIdle || lab.stepsSent > 0 { FuzzProgress(lab: lab) }
                LabNotice(lab: lab)
                Group {
                    Section {
                        TextField("Une trame par ligne (facultatif)", text: $lab.fuzz.initFrames, axis: .vertical)
                            .font(.callout.monospaced())
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if !lab.fuzz.initFrames.isEmpty {
                            LabeledSlider(title: "Pause après chaque trame", value: $lab.fuzz.initDelayMs, range: 20...3000, unit: "ms")
                        }
                    } header: {
                        Text("Trame d'initialisation")
                    }
                    Section {
                        HexField(title: "Trame de base", text: $lab.hex)
                        Toggle("Combiner 2 octets", isOn: $lab.fuzz.isPaired)
                        BytePills(lab: lab)
                        ChecksumEditor(settings: $lab.checksum, length: [UInt8](hex: lab.hex)?.count ?? 0)
                    } header: {
                        Text("Octets à faire varier")
                    } footer: {
                        Text(lab.fuzz.isPaired ? "Choisissez 2 octets, par exemple commande et sous-commande : toutes leurs combinaisons sont essayées." : "Les octets choisis varient l'un après l'autre.")
                    }
                    let pair = lab.fuzz.indices.sorted()
                    if lab.fuzz.isPaired {
                        ValuesSection(title: pair.first.map { "Valeurs de l'octet \($0)" } ?? "Valeurs du premier octet", values: $lab.fuzz.first)
                        ValuesSection(title: pair.count == 2 ? "Valeurs de l'octet \(pair[1])" : "Valeurs du second octet", values: $lab.fuzz.second)
                    } else { ValuesSection(title: "Valeurs", values: $lab.fuzz.first) }
                    PaceSection(settings: $lab.fuzz)
                }
                .disabled(!isIdle)
                ReactionsSection(lab: lab) { noting = $0 }
                SessionsSection(lab: lab).disabled(!isIdle)
            }
            .themedRows()
        }
        .themedBackground()
        .safeAreaBar(edge: .bottom) { FuzzControls(lab: lab) { noting = lab.mark() } }
        .sheet(isPresented: Binding { noting != nil } set: { if !$0 { noting = nil } }) {
            if let index = lab.reactions.firstIndex(where: { $0.id == noting }) { NoteSheet(lab: lab, reaction: $lab.reactions[index]) }
        }
        .onChange(of: isIdle, initial: true) { _, idle in UIApplication.shared.isIdleTimerDisabled = !idle }
        // Quitter l'écran cacherait l'arrêt d'urgence.
        .onDisappear {
            lab.stop()
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }
}

private struct FuzzProgress: View {
    let lab: LabModel

    var body: some View {
        Section(lab.phase == .paused ? "En pause" : lab.phase == .running ? "En cours" : "Dernier passage") {
            ProgressView(value: Double(lab.stepsSent), total: Double(max(1, lab.plan.count))) {
                Text("Trame \(lab.stepsSent) sur \(lab.plan.count)").monospacedDigit()
            }
            if let last = lab.recent.first { SentRow(sent: last) }
        }
    }
}

struct SentRow: View {
    let sent: Reaction.Sent

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let index = sent.index, let value = sent.value {
                let second = sent.index2.flatMap { index in sent.value2.map { ", octet \(index) = \(String(format: "0x%02X", $0))" } } ?? ""
                Text("Octet \(index) = \(String(format: "0x%02X", value))\(second)").font(.subheadline.weight(.semibold)).monospacedDigit()
            } else {
                Text("Trame d'initialisation ou de base").font(.subheadline.weight(.semibold))
            }
            Text(sent.frame).font(.footnote.monospaced()).textSelection(.enabled)
        }
    }
}

private struct BytePills: View {
    let lab: LabModel
    var theme = ThemeManager()

    var body: some View {
        let bytes = [UInt8](hex: lab.hex) ?? []
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 54), spacing: 8)], spacing: 8) {
            ForEach(Array(bytes.enumerated()), id: \.offset) { index, byte in
                let selected = lab.fuzz.indices.contains(index)
                let reserved = lab.checksum.kind != .none && lab.checksum.at == index
                let isFull = lab.fuzz.isPaired && lab.fuzz.indices.count >= 2 && !selected
                Button { lab.fuzz.indices.formSymmetricDifference([index]) } label: {
                    VStack(spacing: 1) {
                        Text("\(index)").font(.caption2)
                        Text(String(format: "%02X", byte)).font(.callout.monospaced().weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .foregroundStyle(selected ? theme.onAccent : .primary)
                    .background(selected ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.primary.opacity(0.08)), in: .capsule)
                    .opacity(reserved || isFull ? 0.35 : 1)
                }
                .buttonStyle(.plain)
                .disabled(reserved || isFull)
                .accessibilityLabel("Octet \(index), valeur \(String(format: "%02X", byte))\(reserved ? ", checksum" : "")")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        // Une trame raccourcie ne doit pas garder d'octets choisis hors de ses limites.
        .onChange(of: bytes.count) { _, count in lab.fuzz.indices = lab.fuzz.indices.filter { $0 < count } }
        .onChange(of: lab.fuzz.isPaired) { _, paired in if paired { lab.fuzz.indices = Set(lab.fuzz.indices.sorted().prefix(2)) } }
    }
}

private struct ValuesSection: View {
    let title: String
    @Binding var values: FuzzValues

    var body: some View {
        Section(title) {
            Picker("Mode", selection: $values.mode) { ForEach(FuzzValues.Mode.allCases) { Text($0.label).tag($0) } }
                .pickerStyle(.segmented)
            switch values.mode {
            case .list:
                TextField("00 10-1f a0-af", text: $values.values, axis: .vertical)
                    .font(.body.monospaced()).textInputAutocapitalization(.never).autocorrectionDisabled()
                Text(values.ranges == nil ? "Plages illisibles. Exemple : 00 10-1f a0-af" : "\(values.count) valeurs")
                    .font(.caption).foregroundStyle(values.ranges == nil ? .red : .secondary)
            case .sweep:
                ByteField(title: "De", value: $values.from)
                ByteField(title: "À", value: $values.to)
            case .bits: Text("Inverse chacun des 8 bits de l'octet, un par un.").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

private struct PaceSection: View {
    @Binding var settings: FuzzSettings

    var body: some View {
        Section {
            LabeledSlider(title: "Délai entre deux trames", value: $settings.delayMs, range: 20...3000, unit: "ms")
        } footer: {
            let duration = Duration.seconds(Double(settings.frameCount) * settings.delayMs / 1000)
            Text("\(settings.frameCount) trames, au moins \(duration.formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide, maximumUnitCount: 2))).")
        }
    }
}

private struct ReactionsSection: View {
    let lab: LabModel
    let edit: (Reaction.ID) -> Void

    var body: some View {
        if lab.reactions.isEmpty {
            Section("Réactions marquées") { Text("Aucune pour l'instant.").foregroundStyle(.secondary) }
        }
        ForEach(Reaction.Category.allCases.map(Optional.some) + [nil], id: \.self) { category in
            let reactions = lab.reactions.filter { $0.category == category }
            if !reactions.isEmpty {
                Section("Réactions · \(category?.label ?? "À classer")") {
                    ForEach(reactions) { reaction in
                        Button { edit(reaction.id) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(reaction.note.isEmpty ? "Sans note" : reaction.note)
                                if let sent = reaction.frame { SentRow(sent: sent) }
                            }
                        }
                        .tint(.primary)
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { reactions[$0].id }
                        lab.reactions.removeAll { ids.contains($0.id) }
                    }
                }
            }
        }
        if !lab.reactions.isEmpty {
            Section {
                Button("Enregistrer dans un pilote", systemImage: "square.and.arrow.down.on.square") { lab.export(lab.sessionItems) }
                    .disabled(lab.phase != .idle || lab.sessionItems.isEmpty)
                ShareLink("Exporter le rapport", export: .report("LEDCore fuzzer") { lab.report() })
            } footer: {
                if lab.sessionItems.isEmpty { Text("Classez au moins une réaction (ON, OFF, couleur…) pour l'enregistrer dans un pilote.") }
            }
        }
    }
}

private struct SessionsSection: View {
    let lab: LabModel
    @State private var isNaming = false
    @State private var name = ""

    var body: some View {
        if !lab.sessions.isEmpty {
            Section {
                ForEach(lab.sessions) { session in
                    Button { lab.load(session) } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(session.name)
                                Text("\(session.date.formatted(date: .abbreviated, time: .shortened)) · \(session.reactions.count) réaction\(session.reactions.count > 1 ? "s" : "")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if session.id == lab.sessionID { Image(systemName: "checkmark").accessibilityLabel("Session ouverte") }
                        }
                    }
                    .tint(.primary)
                }
                .onDelete { offsets in offsets.map { lab.sessions[$0].id }.forEach(lab.deleteSession) }
                if let current = lab.sessions.first(where: { $0.id == lab.sessionID }) {
                    Button("Renommer la session ouverte", systemImage: "pencil") {
                        name = current.name
                        isNaming = true
                    }
                    .alert("Nom de la session", isPresented: $isNaming) {
                        TextField("Nom", text: $name)
                        Button("Enregistrer") { lab.renameSession(name) }
                        Button("Annuler", role: .cancel) {}
                    }
                    Button("Nouvelle session", systemImage: "plus") { lab.newSession() }
                }
            } header: {
                Text("Sessions enregistrées")
            } footer: {
                Text("Une session s'enregistre d'elle-même dès la première réaction marquée.")
            }
        }
    }
}

/// Toujours visibles pendant les essais.
private struct FuzzControls: View {
    let lab: LabModel
    let mark: () -> Void
    var theme = ThemeManager()

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            VStack(spacing: 10) {
                if lab.phase == .idle {
                    HStack(spacing: 10) {
                        Button { Task { await lab.start() } } label: {
                            Label("Lancer", systemImage: "play.fill").frame(maxWidth: .infinity, minHeight: 36)
                        }
                        .prominent()
                        .disabled(!lab.fuzz.isComplete || !lab.canSend)
                        Button { Task { await lab.restoreBase() } } label: {
                            Label("Trame de base", systemImage: "arrow.uturn.backward").frame(minHeight: 36)
                        }
                        .buttonStyle(.glass)
                        .tint(.primary)
                        .disabled(lab.link != .ready || lab.writeChannel == nil)
                    }
                } else {
                    Button(action: mark) {
                        Label("Marquer une réaction !", systemImage: "hand.tap.fill").font(.title3.weight(.bold)).frame(maxWidth: .infinity, minHeight: 56)
                    }
                    .prominent()
                    .sensoryFeedback(.success, trigger: lab.reactions.count)
                    HStack(spacing: 10) {
                        Button { lab.togglePause() } label: {
                            Label(lab.phase == .paused ? "Reprendre" : "Pause", systemImage: lab.phase == .paused ? "play.fill" : "pause.fill")
                                .frame(maxWidth: .infinity, minHeight: 36)
                        }
                        .buttonStyle(.glass)
                        .tint(.primary)
                        Button { lab.stop() } label: {
                            Label("Arrêt d'urgence", systemImage: "stop.fill").frame(maxWidth: .infinity, minHeight: 36)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(.red)
                    }
                }
            }
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
    }
}

private struct NoteSheet: View {
    let lab: LabModel
    @Binding var reaction: Reaction
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section("Qu'avez-vous vu ?") {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
                            ForEach(Reaction.Category.allCases) { category in
                                EffectButton(name: category.label, selected: reaction.category == category) {
                                    reaction.category = reaction.category == category ? nil : category
                                }
                            }
                        }
                        TextField("Note : passe au vert, clignote…", text: $reaction.note, axis: .vertical)
                    }
                    Section {
                        ForEach(reaction.recent, id: \.step) { sent in
                            HStack {
                                Button { reaction.chosen = sent.step } label: {
                                    HStack {
                                        Image(systemName: reaction.frame?.step == sent.step ? "checkmark.circle.fill" : "circle")
                                        SentRow(sent: sent).frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .contentShape(.rect)
                                }
                                .accessibilityAddTraits(reaction.frame?.step == sent.step ? .isSelected : [])
                                Button("Renvoyer", systemImage: "paperplane") { Task { await lab.resend(sent.frame) } }
                                    .labelStyle(.iconOnly)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .disabled(!lab.canSend)
                            }
                            .buttonStyle(.borderless)
                            .tint(.primary)
                        }
                    } header: {
                        Text("Trame responsable")
                    } footer: {
                        Text("De la plus récente à la plus ancienne. La réaction vient souvent d'une trame un peu antérieure : renvoyez-les pour vérifier, puis cochez la bonne.")
                    }
                    if lab.phase == .idle {
                        Section {
                            Button("Ouvrir dans le constructeur") {
                                dismiss()
                                lab.edit(reaction.tokens)
                            }
                            Button("Enregistrer dans un pilote") {
                                dismiss()
                                lab.export([ExportItem(reaction)])
                            }
                            .disabled(reaction.category == .clock)
                        } footer: {
                            if reaction.category == .clock { Text("Une mise à l'heure s'écrit dans le code du pilote : aucun bloc ne fournit l'heure.") }
                        }
                    }
                }
                .themedRows()
            }
            .themedBackground()
            .navigationTitle("Réaction")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if lab.phase == .paused {
                    ToolbarItem(placement: .cancellationAction) { Button("Rester en pause") { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(lab.phase == .paused ? "Continuer" : "OK") {
                        if lab.phase == .paused { lab.togglePause() }
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
