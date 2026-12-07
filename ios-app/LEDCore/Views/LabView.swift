import SwiftUI

struct LabView: View {
    let model: AppModel

    var body: some View {
        NavigationStack {
            List {
                Group {
                    TargetSection(model: model)
                    if model.lab.target != nil {
                        Section {
                            NavigationLink { FuzzerView(model: model) } label: { Label("Fuzzer d'octets", systemImage: "dice") }
                            NavigationLink { SnifferView(model: model) } label: { Label("Sniffer RX", systemImage: "ear") }
                            if let id = model.lab.target, model.devices.device(id) != nil {
                                NavigationLink { TestBenchView(model: model, id: id) } label: { Label("Banc d'essai du pilote", systemImage: "checklist") }
                            }
                        }
                        FrameSection(lab: model.lab)
                        GATTSections(model: model)
                    }
                    PinnedSection(lab: model.lab)
                }
                .themedRows()
            }
            .themedBackground()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Labo BLE")
        }
    }
}

private struct TargetSection: View {
    let model: AppModel

    var body: some View {
        let lab = model.lab, bridge = model.bridge
        Section {
            BluetoothNotice(availability: bridge.availability)
            if let name = lab.targetName {
                LabeledContent(name, value: lab.link.label)
                Button("Changer d'appareil") { lab.close() }.disabled(lab.phase != .idle)
            } else {
                ForEach(model.devices.devices) { device in
                    Button { lab.open(device.id) } label: { LabeledContent(device.name, value: (bridge.links[device.id] ?? .disconnected).label) }
                }
                Button(bridge.isScanning ? "Arrêter la recherche" : "Rechercher un autre appareil", systemImage: "dot.radiowaves.left.and.right") {
                    bridge.setScanning(!bridge.isScanning)
                }
                .disabled(bridge.availability != .ready)
                let saved = Set(model.devices.devices.map(\.id))
                ForEach(bridge.discoveries.values.byProximity.filter { !saved.contains($0.id) }) { discovery in
                    Button {
                        bridge.setScanning(false)
                        lab.open(discovery.id)
                    } label: { DiscoveryLabel(discovery: discovery, match: model.engine.match(discovery)) }
                }
            }
        } header: {
            Text("Appareil étudié")
        } footer: {
            if lab.target == nil { Text("N'explorez que vos propres appareils : une trame inconnue peut changer leurs réglages.") }
        }
    }
}

private struct FrameSection: View {
    @Bindable var lab: LabModel
    @State private var preview = ""
    @State private var naming = false
    @State private var name = ""

    private struct Input: Equatable {
        var hex: String
        var checksum: ChecksumSettings
    }

    var body: some View {
        Section {
            HexField(title: "Trame hexadécimale", text: $lab.hex)
            ChecksumEditor(settings: $lab.checksum, length: [UInt8](hex: lab.hex)?.count ?? 0)
            if lab.checksum.kind != .none {
                VStack(alignment: .leading) {
                    Text("Trame envoyée").font(.caption).foregroundStyle(.secondary)
                    Text(preview).font(.callout.monospaced()).textSelection(.enabled)
                }
            }
            LabeledContent("Canal", value: lab.writeChannel ?? "à choisir plus bas")
            HStack {
                Button("Envoyer", systemImage: "paperplane.fill") { Task { await lab.send() } }
                    .prominent()
                    .disabled(lab.link != .ready || lab.writeChannel == nil || [UInt8](hex: lab.hex) == nil)
                Button("Épingler", systemImage: "pin") {
                    name = ""
                    naming = true
                }
                .buttonStyle(.glass)
                .tint(.primary)
                .disabled([UInt8](hex: lab.hex) == nil)
            }
            if let message = lab.message { Text(message).font(.footnote) }
        } header: {
            Text("Éditeur de trame")
        }
        .disabled(lab.phase != .idle)
        .task(id: Input(hex: lab.hex, checksum: lab.checksum)) {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            do { preview = try await lab.sealed().hex } catch { preview = error.localizedDescription }
        }
        .alert("Épingler la trame", isPresented: $naming) {
            TextField("Nom", text: $name)
            Button("Épingler") { lab.pin(named: name.isEmpty ? lab.hex : name) }
            Button("Annuler", role: .cancel) {}
        }
    }
}

struct HexField: View {
    let title: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField(title, text: $text, axis: .vertical)
                .font(.body.monospaced())
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
            let count = [UInt8](hex: text)?.count
            Text(count.map { "\($0) octets" } ?? "Hexadécimal invalide").font(.caption).foregroundStyle(count == nil ? .red : .secondary)
        }
    }
}

/// Un octet saisi en hexadécimal.
struct ByteField: View {
    let title: String
    @Binding var value: UInt8
    @State private var text = ""

    var body: some View {
        LabeledContent(title) {
            TextField(title, text: $text)
                .font(.body.monospaced())
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .frame(maxWidth: 80)
        }
        .onAppear { text = String(format: "%02x", value) }
        .onChange(of: text) { _, text in if let byte = UInt8(text, radix: 16) { value = byte } }
    }
}

private struct ChecksumEditor: View {
    @Binding var settings: ChecksumSettings
    let length: Int
    @State private var draft = ""

    var body: some View {
        Picker("Checksum", selection: $settings.kind) { ForEach(ChecksumSettings.Kind.allCases) { Text($0.label).tag($0) } }
        if settings.kind != .none {
            Stepper("À partir de l'octet \(settings.from)", value: $settings.from, in: 0...max(0, length - 1))
            Toggle("Remplacer un octet existant", isOn: Binding { settings.at != nil } set: { settings.at = $0 ? max(0, length - 1) : nil })
            if let at = settings.at {
                Stepper("Octet remplacé : \(at)", value: Binding { at } set: { settings.at = $0 }, in: 0...max(0, length - 1))
            }
        }
        if settings.kind == .crc8 {
            ByteField(title: "Polynôme", value: $settings.poly)
            ByteField(title: "Valeur initiale", value: $settings.initial)
            ByteField(title: "XOR final", value: $settings.xorOut)
            Toggle("Bits inversés", isOn: $settings.reflected)
        }
        if settings.kind == .custom {
            // Exécuté seulement sur demande : un script à moitié tapé pourrait boucler sans fin.
            TextField("return bytes[1] ^ 0x55", text: $draft, axis: .vertical)
                .font(.callout.monospaced())
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .onAppear { draft = settings.source }
                .onChange(of: settings.source) { _, source in draft = source }
            Button("Appliquer le script") { settings.source = draft }.disabled(draft == settings.source)
        }
    }
}

private struct GATTSections: View {
    let model: AppModel

    var body: some View {
        let services = model.lab.services
        ForEach(services.map(\.service).uniqued, id: \.self) { service in
            Section("Service \(service)") {
                ForEach(services.filter { $0.service == service }, id: \.uuid) { CharacteristicRow(model: model, characteristic: $0) }
            }
        }
    }
}

private struct CharacteristicRow: View {
    let model: AppModel
    let characteristic: GATTCharacteristic

    private static let labels = [
        "read": "lecture", "write": "écriture", "writeWithoutResponse": "écriture sans réponse", "notify": "notification", "indicate": "indication",
    ]
    private func can(_ names: String...) -> Bool { names.contains(where: characteristic.properties.contains) }

    var body: some View {
        if let id = model.lab.target {
            let uuid = characteristic.uuid
            let isTarget = model.lab.writeChannel == uuid
            let listening = model.bridge.subscriptions[id]?.contains(uuid) ?? false
            VStack(alignment: .leading, spacing: 8) {
                Text(uuid).font(.body.monospaced().weight(.semibold)).textSelection(.enabled)
                Text(characteristic.properties.map { Self.labels[$0] ?? $0 }.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                HStack {
                    if can("write", "writeWithoutResponse") {
                        Button(isTarget ? "Canal choisi" : "Écrire ici") { model.lab.characteristic = uuid }.disabled(isTarget)
                    }
                    if can("read") { Button("Lire") { model.bridge.read(id, characteristic: uuid) } }
                    if can("notify", "indicate") {
                        Button(listening ? "Ne plus écouter" : "Écouter") { model.bridge.subscribe(id, characteristic: uuid, enabled: !listening) }
                    }
                }
                .buttonStyle(.bordered)
                .disabled(model.lab.link != .ready || model.lab.phase != .idle)
            }
        }
    }
}

private struct PinnedSection: View {
    let lab: LabModel

    var body: some View {
        Section {
            if lab.pinned.isEmpty { Text("Épinglez une trame depuis l'éditeur pour la retrouver ici.").foregroundStyle(.secondary) }
            ForEach(lab.pinned) { frame in
                HStack {
                    Button { lab.load(frame) } label: {
                        VStack(alignment: .leading) {
                            Text(frame.name)
                            Text(frame.checksum.kind == .none ? frame.hex : "\(frame.hex) + \(frame.checksum.kind.label)")
                                .font(.caption.monospaced()).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Button("Envoyer \(frame.name)", systemImage: "paperplane") {
                        lab.load(frame)
                        Task { await lab.send() }
                    }
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
                    .disabled(lab.link != .ready || lab.writeChannel == nil)
                }
                .buttonStyle(.borderless)
            }
            .onDelete { offsets in offsets.map { lab.pinned[$0].id }.forEach(lab.unpin) }
        } header: {
            Text("Trames épinglées")
        }
        .disabled(lab.phase != .idle)
    }
}

struct SnifferView: View {
    let model: AppModel
    @State private var shown: [LogStore.Entry] = []

    var body: some View {
        List {
            Group {
                Section {
                    if shown.isEmpty { Text("Rien reçu pour l'instant. Choisissez « Écouter » sur un canal de notification.").foregroundStyle(.secondary) }
                    ForEach(shown) { LogRow(entry: $0, device: nil) }
                } footer: {
                    let channels = model.lab.target.flatMap { model.bridge.subscriptions[$0] } ?? []
                    Text(channels.isEmpty ? "Aucun canal écouté." : "Canaux écoutés : \(channels.sorted().joined(separator: ", "))")
                }
            }
            .themedRows()
        }
        .themedBackground()
        .navigationTitle("Sniffer RX")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            while !Task.isCancelled {
                let next = model.log.entries.filter { $0.kind == .rx && $0.device == model.lab.target }.suffix(300).reversed()
                if next.first?.id != shown.first?.id || next.count != shown.count { shown = Array(next) }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }
}

extension Sequence where Element: Hashable {
    /// Sans doublons, dans l'ordre d'origine.
    var uniqued: [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
