import SwiftUI

struct FuzzerView: View {
    let model: AppModel
    @State private var noting: Reaction.ID?
    @State private var exporting = false

    private var lab: LabModel { model.lab }
    private var isIdle: Bool { lab.phase == .idle }

    var body: some View {
        @Bindable var lab = model.lab
        List {
            Group {
                if !isIdle || lab.stepsSent > 0 { FuzzProgress(lab: lab) }
                if let message = lab.message { Section { Text(message).font(.footnote) } }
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
                        BytePills(lab: lab)
                    } header: {
                        Text("Octets à faire varier")
                    } footer: {
                        Text("Les octets choisis varient l'un après l'autre. Checksum : \(lab.checksum.kind.label), réglable dans l'éditeur de trame.")
                    }
                    ModeSection(settings: $lab.fuzz)
                }
                .disabled(!isIdle)
                ReactionsSection(lab: lab, exporting: exporting, edit: { noting = $0 }, export: { Task { await export() } })
            }
            .themedRows()
        }
        .themedBackground()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Fuzzer")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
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

    private func export() async {
        exporting = true
        defer { exporting = false }
        do { lab.message = "Enregistré sur le Mac : data/\(try await model.server.upload(lab.report(), to: "/api/re/export"))" }
        catch { lab.message = "Envoi impossible : \(error.localizedDescription)" }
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
                Text("Octet \(index) = \(String(format: "0x%02X", value))").font(.subheadline.weight(.semibold)).monospacedDigit()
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
                Button { lab.fuzz.indices.formSymmetricDifference([index]) } label: {
                    VStack(spacing: 1) {
                        Text("\(index)").font(.caption2)
                        Text(String(format: "%02X", byte)).font(.callout.monospaced().weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .foregroundStyle(selected ? theme.onAccent : .primary)
                    .background(selected ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.primary.opacity(0.08)), in: .capsule)
                    .opacity(reserved ? 0.35 : 1)
                }
                .buttonStyle(.plain)
                .disabled(reserved)
                .accessibilityLabel("Octet \(index), valeur \(String(format: "%02X", byte))\(reserved ? ", checksum" : "")")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        // Une trame raccourcie ne doit pas garder d'octets choisis hors de ses limites.
        .onChange(of: bytes.count) { _, count in lab.fuzz.indices = lab.fuzz.indices.filter { $0 < count } }
    }
}

private struct ModeSection: View {
    @Binding var settings: FuzzSettings

    var body: some View {
        Section {
            Picker("Mode", selection: $settings.mode) { ForEach(FuzzSettings.Mode.allCases) { Text($0.label).tag($0) } }
                .pickerStyle(.segmented)
            switch settings.mode {
            case .list: HexField(title: "Valeurs à essayer", text: $settings.values)
            case .sweep:
                ByteField(title: "De", value: $settings.from)
                ByteField(title: "À", value: $settings.to)
            case .bits: Text("Inverse chacun des 8 bits de l'octet, un par un.").font(.footnote).foregroundStyle(.secondary)
            }
            LabeledSlider(title: "Délai entre deux trames", value: $settings.delayMs, range: 20...3000, unit: "ms")
        } header: {
            Text("Valeurs")
        } footer: {
            let values = switch settings.mode {
            case .list: [UInt8](hex: settings.values)?.count ?? 0
            case .sweep: max(0, Int(settings.to) - Int(settings.from) + 1)
            case .bits: 8
            }
            let frames = settings.indices.count * (values + 1)
            let duration = Duration.seconds(Double(frames) * settings.delayMs / 1000)
            Text("\(frames) trames, au moins \(duration.formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide, maximumUnitCount: 2))).")
        }
    }
}

private struct ReactionsSection: View {
    let lab: LabModel
    let exporting: Bool
    let edit: (Reaction.ID) -> Void
    let export: () -> Void

    var body: some View {
        Section("Réactions marquées") {
            if lab.reactions.isEmpty { Text("Aucune pour l'instant.").foregroundStyle(.secondary) }
            ForEach(lab.reactions) { reaction in
                Button { edit(reaction.id) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(reaction.note.isEmpty ? "Sans note" : reaction.note)
                        if let sent = reaction.recent.first { SentRow(sent: sent) }
                    }
                }
                .tint(.primary)
            }
            .onDelete { lab.reactions.remove(atOffsets: $0) }
            Button("Envoyer au Mac", systemImage: "square.and.arrow.up", action: export).disabled(lab.reactions.isEmpty || exporting)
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
                        .disabled(lab.fuzz.indices.isEmpty || lab.link != .ready || lab.writeChannel == nil)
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
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section("Qu'avez-vous vu ?") {
                    TextField("Ex. : passe au vert, clignote…", text: $reaction.note, axis: .vertical).focused($focused)
                }
                Section {
                    ForEach(reaction.recent, id: \.step) { SentRow(sent: $0) }
                } header: {
                    Text("Dernières trames")
                } footer: {
                    Text("De la plus récente à la plus ancienne. La réaction vient souvent d'une trame un peu antérieure.")
                }
            }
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
        .onAppear { focused = reaction.note.isEmpty }
    }
}
