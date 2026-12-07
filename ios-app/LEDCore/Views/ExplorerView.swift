import SwiftUI

/// Étape 1 : tout ce que l'appareil annonce et échange, et ce qui change d'une trame à l'autre.
struct ExplorerView: View {
    let model: AppModel
    @State private var isComparing = false

    var body: some View {
        let lab = model.lab
        List {
            Group {
                TargetSection(model: model)
                if let id = lab.target {
                    IdentitySection(model: model, id: id)
                    GATTSections(model: model)
                    CaptureSection(model: model)
                }
            }
            .themedRows()
        }
        .themedBackground()
        .safeAreaBar(edge: .bottom) {
            if !lab.compared.isEmpty { ComparisonBar(lab: lab) { isComparing = true } }
        }
        .sheet(isPresented: $isComparing) { ComparisonSheet(lab: lab) }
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

private struct IdentitySection: View {
    let model: AppModel
    let id: UUID

    var body: some View {
        let bridge = model.bridge, ad = bridge.discoveries[id]
        Section {
            if let name = ad?.name ?? model.devices.device(id)?.hardwareName { row("Nom Bluetooth", name) }
            if let rssi = bridge.metrics[id]?.rssi ?? ad?.rssi { row("Signal", "\(rssi) dBm") }
            if let mtu = bridge.mtu(id) { row("MTU négocié", "\(mtu) octets, \(mtu - 3) utiles") }
            if let services = ad?.serviceUUIDs, !services.isEmpty { row("Services annoncés", services.joined(separator: ", ")) }
            if let data = ad?.manufacturerData, data.count >= 2 {
                row("Constructeur", String(format: "0x%04X", Int(data[1]) << 8 | Int(data[0])))
                VStack(alignment: .leading, spacing: 6) {
                    Text("Données constructeur, \(data.count - 2) octets").font(.subheadline)
                    Text(data.dropFirst(2).hex).font(.footnote.monospaced())
                    Text(data.dropFirst(2).ascii).font(.footnote.monospaced()).foregroundStyle(.secondary)
                }
                .textSelection(.enabled)
            }
        } header: {
            Text("Identité")
        } footer: {
            if ad == nil { Text("Un appareil connecté ne s'annonce plus. Pour lire son annonce, déconnectez-le puis lancez une recherche.") }
        }
        // Le MTU est négocié un peu après la connexion.
        .task(id: id) {
            while !Task.isCancelled {
                bridge.refreshRSSI()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        LabeledContent(title) { Text(value).monospacedDigit().textSelection(.enabled) }
    }
}

extension Sequence<UInt8> {
    /// Un point pour chaque octet qui n'est pas un caractère affichable.
    var ascii: String { String(map { (0x20...0x7e).contains($0) ? Character(UnicodeScalar($0)) : "." }) }
}

private struct GATTSections: View {
    let model: AppModel

    var body: some View {
        let services = model.lab.services
        if !services.isEmpty {
            Section("Services et caractéristiques") {
                ForEach(services.map(\.service).uniqued, id: \.self) { service in
                    let channels = services.filter { $0.service == service }
                    DisclosureGroup {
                        ForEach(channels, id: \.uuid) { CharacteristicRow(model: model, characteristic: $0) }
                    } label: {
                        LabeledContent { Text("\(channels.count)") } label: { Text(service).font(.body.monospaced()).lineLimit(1).truncationMode(.middle) }
                    }
                }
                LabeledContent("Canal d'écriture", value: model.lab.writeChannel ?? "à choisir")
            }
        }
    }
}

private struct CharacteristicRow: View {
    let model: AppModel
    let characteristic: GATTCharacteristic

    private static let labels = [
        "read": "lecture", "write": "écriture", "writeWithoutResponse": "écriture sans réponse", "notify": "notification", "indicate": "indication",
        "broadcast": "diffusion", "authenticatedSignedWrites": "écriture signée", "extendedProperties": "propriétés étendues",
        "notifyEncryptionRequired": "notification chiffrée", "indicateEncryptionRequired": "indication chiffrée",
    ]

    var body: some View {
        if let id = model.lab.target {
            let uuid = characteristic.uuid
            let isTarget = model.lab.writeChannel == uuid
            let listening = model.bridge.subscriptions[id]?.contains(uuid) ?? false
            VStack(alignment: .leading, spacing: 8) {
                Text(uuid).font(.body.monospaced().weight(.semibold)).textSelection(.enabled)
                Text(characteristic.properties.map { Self.labels[$0] ?? $0 }.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                HStack {
                    if characteristic.canWrite {
                        Button(isTarget ? "Canal choisi" : "Écrire ici") { model.lab.characteristic = uuid }.disabled(isTarget)
                    }
                    if characteristic.properties.contains("read") { Button("Lire") { model.bridge.read(id, characteristic: uuid) } }
                    if characteristic.canNotify {
                        Button(listening ? "Ne plus écouter" : "Écouter") { model.bridge.subscribe(id, characteristic: uuid, enabled: !listening) }
                    }
                }
                .buttonStyle(.bordered)
                .disabled(model.lab.link != .ready || model.lab.phase != .idle)
            }
        }
    }
}

// MARK: Capture

private struct CaptureSection: View {
    let model: AppModel
    @State private var shown: [LogStore.Entry] = []
    @State private var kind: LogStore.Kind?
    @State private var isPaused = false
    /// « Vider » ne touche pas à la Console, qui partage ce journal.
    @State private var cleared = -1

    private struct Filter: Equatable {
        var target: UUID?
        var kind: LogStore.Kind?
        var isPaused: Bool
        var cleared: Int
    }

    var body: some View {
        let lab = model.lab
        Section {
            Picker("Sens", selection: $kind) {
                Text("Tout").tag(LogStore.Kind?.none)
                Text("RX reçues").tag(LogStore.Kind?.some(.rx))
                Text("TX envoyées").tag(LogStore.Kind?.some(.tx))
            }
            .pickerStyle(.segmented)
            HStack {
                Button("Tout écouter", systemImage: "ear") { lab.listenToAll() }.disabled(lab.link != .ready)
                Spacer()
                Button(isPaused ? "Reprendre" : "Pause", systemImage: isPaused ? "play.fill" : "pause.fill") { isPaused.toggle() }.labelStyle(.iconOnly)
                Button("Vider", systemImage: "trash") { cleared = model.log.entries.last?.id ?? cleared }.labelStyle(.iconOnly)
            }
            .buttonStyle(.bordered)
            if shown.isEmpty { Text("Aucune trame pour l'instant.").foregroundStyle(.secondary) }
            let changes = lab.changes, chosen = Set(lab.compared.map(\.id))
            ForEach(shown) { entry in
                CaptureRow(entry: entry, isChosen: chosen.contains(entry.id), changes: changes, lab: lab)
            }
        } header: {
            Text(isPaused ? "Capture en pause" : "Capture en direct")
        } footer: {
            Text("Touchez 2 ou 3 trames : les octets qui diffèrent sont surlignés.")
        }
        .task(id: Filter(target: lab.target, kind: kind, isPaused: isPaused, cleared: cleared)) {
            repeat {
                let next = model.log.entries.filter {
                    $0.device == lab.target && $0.id > cleared && (kind == nil ? $0.kind == .rx || $0.kind == .tx : $0.kind == kind)
                }.suffix(200).reversed()
                // En pause, seul un changement de filtre ou « Vider » modifie la liste.
                let frozen = isPaused ? Array(next.filter { entry in shown.contains { $0.id == entry.id } }) : Array(next)
                if frozen.map(\.id) != shown.map(\.id) { shown = frozen }
                try? await Task.sleep(for: .milliseconds(250))
            } while !Task.isCancelled && !isPaused
        }
    }
}

private struct CaptureRow: View {
    let entry: LogStore.Entry
    let isChosen: Bool
    let changes: Set<Int>
    let lab: LabModel
    var theme = ThemeManager()

    var body: some View {
        Button { lab.compare(entry) } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle").foregroundStyle(isChosen ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.secondary))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(entry.kind.rawValue).fontWeight(.bold).foregroundStyle(entry.kind.color)
                        Text(entry.date, format: .dateTime.hour().minute().second().secondFraction(.fractional(3))).monospacedDigit()
                        if let channel = entry.characteristic { Text(channel).lineLimit(1) }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    Text(isChosen ? highlighted : AttributedString(entry.text)).font(.footnote.monospaced())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .contextMenu {
            Button("Copier", systemImage: "doc.on.doc") { UIPasteboard.general.string = entry.text }
            Button("Ouvrir dans le constructeur", systemImage: "square.grid.3x1.below.line.grid.1x2") {
                lab.edit(([UInt8](hex: entry.text) ?? []).map(FrameToken.byte))
            }
        }
    }

    private var highlighted: AttributedString {
        entry.text.split(separator: " ").enumerated().reduce(into: AttributedString()) { text, byte in
            var part = AttributedString(byte.element)
            if changes.contains(byte.offset) {
                part.backgroundColor = .orange
                part.foregroundColor = .black
            }
            text += part + AttributedString(" ")
        }
    }
}

private struct ComparisonBar: View {
    let lab: LabModel
    let open: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: open) {
                Text(lab.compared.count < 2 ? "Choisissez une autre trame" : "Comparer : \(lab.changes.count) octet\(lab.changes.count > 1 ? "s" : "") différent\(lab.changes.count > 1 ? "s" : "")")
                    .frame(maxWidth: .infinity, minHeight: 36)
            }
            .prominent()
            .disabled(lab.compared.count < 2)
            Button("Désélectionner", systemImage: "xmark") { lab.clearComparison() }
                .labelStyle(.iconOnly).frame(minHeight: 36).buttonStyle(.glass).tint(.primary)
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
    }
}

/// Trames alignées octet par octet, 8 par ligne.
private struct ComparisonSheet: View {
    let lab: LabModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let frames = lab.compared.compactMap { [UInt8](hex: $0.text) }, changes = lab.changes
        NavigationStack {
            List {
                Group {
                    Section {
                        Text(changes.isEmpty ? "Trames identiques." : "Octets différents : \(changes.sorted().map(String.init).joined(separator: ", "))").font(.headline)
                    }
                    Section("Octet par octet") {
                        ForEach(Array(stride(from: 0, to: frames.map(\.count).max() ?? 0, by: 8)), id: \.self) { start in
                            Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                                GridRow { ForEach(start..<start + 8, id: \.self) { Text("\($0)").font(.caption2).foregroundStyle(.secondary) } }
                                ForEach(frames.indices, id: \.self) { row in
                                    GridRow { ForEach(start..<start + 8, id: \.self) { cell(frames[row], $0, changes) } }
                                }
                            }
                            .accessibilityHidden(true)
                        }
                    }
                    Section("Continuer avec") {
                        ForEach(lab.compared) { entry in
                            Button {
                                dismiss()
                                lab.edit(([UInt8](hex: entry.text) ?? []).map(FrameToken.byte))
                            } label: {
                                VStack(alignment: .leading) {
                                    Text("Ouvrir dans le constructeur")
                                    Text(entry.text).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                        }
                    }
                }
                .themedRows()
            }
            .themedBackground()
            .navigationTitle("Comparaison")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer", systemImage: "xmark") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func cell(_ frame: [UInt8], _ index: Int, _ changes: Set<Int>) -> some View {
        let changed = changes.contains(index)
        return Text(frame.indices.contains(index) ? String(format: "%02X", frame[index]) : changed ? "–" : " ")
            .font(.callout.monospaced().weight(changed ? .bold : .regular))
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 30)
            .foregroundStyle(changed ? .black : .primary)
            .background(changed ? AnyShapeStyle(.orange) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 8))
    }
}
