import SwiftUI

/// Découverte, appairage et gestion des appareils.
struct DevicesView: View {
    let model: AppModel
    @State private var board: SignalBoard
    @State private var showAll = false
    @State private var pairing: Discovery?

    init(model: AppModel) {
        self.model = model
        _board = State(initialValue: SignalBoard(devices: model.devices))
    }

    var body: some View {
        NavigationStack {
            List {
                Group {
                    BluetoothNotice(availability: model.bridge.availability)
                    Section("Appareils appairés") {
                        if model.devices.devices.isEmpty { Text("Aucun appareil appairé.").foregroundStyle(.secondary) }
                        ForEach(board.paired, id: \.self) { id in
                            if let device = model.devices.device(id) {
                                NavigationLink(value: id) { PairedRow(model: model, device: device, rssi: board.signals[id]) }
                            }
                        }
                    }
                    Section {
                        if !board.isSorted {
                            HStack(spacing: 12) {
                                ProgressView()
                                Text("Mesure des signaux…").foregroundStyle(.secondary)
                            }
                        } else if shown.isEmpty {
                            Text("Aucun nouvel appareil LED à portée.").foregroundStyle(.secondary)
                        }
                        ForEach(shown) { discovery in
                            Button { pairing = discovery } label: {
                                HStack {
                                    DiscoveryLabel(discovery: discovery, match: model.engine.match(discovery), showsSignal: false)
                                    Spacer()
                                    SignalLabel(rssi: discovery.rssi)
                                }
                                .contentShape(.rect)
                            }
                            .tint(.primary)
                            .accessibilityHint("Appairer")
                        }
                        Toggle("Afficher les appareils non reconnus", isOn: $showAll)
                    } header: {
                        Text("Nouveaux appareils détectés")
                    } footer: {
                        Text("Du signal le plus fort au plus faible. L'ordre ne change que si vous actualisez.")
                    }
                }
                .themedRows()
            }
            .themedBackground()
            .navigationTitle("Appareils")
            .navigationDestination(for: UUID.self) { DeviceSettingsView(model: model, id: $0) }
            .refreshable { await measure() }
            .toolbar { Button("Actualiser", systemImage: "arrow.clockwise") { Task { await measure() } } }
        }
        .sheet(item: $pairing) { PairingView(model: model, discovery: $0) }
        // Sur la pile entière : revenir d'une fiche ne relance pas le tri.
        .task {
            await measure()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                // Onglet quitté pendant l'attente : ne pas relancer la recherche.
                if Task.isCancelled { return }
                // iOS suspend la recherche avec l'app : la reprendre au retour, sans retrier.
                if !model.bridge.isScanning, UIApplication.shared.applicationState == .active { model.bridge.setScanning(true) }
                model.bridge.refreshRSSI()
                board.refresh()
            }
        }
        .onDisappear { model.bridge.setScanning(false) }
    }

    private var shown: [Discovery] { board.found.filter { showAll || model.engine.match($0) != nil } }

    /// Écoute deux secondes, puis trie une fois.
    private func measure() async {
        model.bridge.setScanning(true)
        model.bridge.refreshRSSI()
        board.refresh()
        try? await Task.sleep(for: .seconds(2))
        if !Task.isCancelled { board.sort() }
    }
}

private struct PairedRow: View {
    let model: AppModel
    let device: SavedDevice
    let rssi: Int?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: model.devices.icon(device)).font(.title3).frame(width: 32).accessibilityHidden(true)
            VStack(alignment: .leading) {
                Text(device.name)
                Text((model.bridge.links[device.id] ?? .disconnected).label).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            SignalLabel(rssi: rssi)
        }
    }
}

/// Barres et valeur en dBm.
struct SignalLabel: View {
    let rssi: Int?

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "cellularbars", variableValue: rssi.map { min(1, max(0.1, Double($0 + 100) / 50)) } ?? 0)
            Text(rssi.map { "\($0) dBm" } ?? "– dBm").font(.caption).monospacedDigit()
        }
        .foregroundStyle(.secondary)
        .accessibilityElement()
        .accessibilityLabel(rssi.map { "Signal \($0) décibels milliwatt" } ?? "Signal inconnu")
    }
}

struct DiscoveryLabel: View {
    let discovery: Discovery
    let match: DriverMatch?
    var showsSignal = true

    var body: some View {
        VStack(alignment: .leading) {
            Text(discovery.name ?? "Sans nom")
            Text([match.map { $0.confidence == "certain" ? "Reconnu" : "À confirmer" } ?? "Non reconnu", match?.mac, showsSignal ? "\(discovery.rssi) dBm" : nil]
                .compactMap(\.self).joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

extension Collection<Discovery> {
    /// Classés par tranches de 10 dBm, puis par identifiant : la liste ne saute pas à chaque annonce.
    var byProximity: [Discovery] {
        sorted { ($1.rssi / 10, $0.id.uuidString) < ($0.rssi / 10, $1.id.uuidString) }
    }
}

/// Associe un appareil à un pilote, puis le fait clignoter pour vérifier que c'est le bon.
private struct PairingView: View {
    let model: AppModel
    let discovery: Discovery
    @Environment(\.dismiss) private var dismiss
    @State private var driverID = ""
    @State private var name = ""
    @State private var icon = ""
    @State private var blinking = false

    private var device: SavedDevice? { model.devices.device(discovery.id) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        LabeledContent("Nom Bluetooth", value: discovery.name ?? "Sans nom")
                        LabeledContent("Signal") { SignalLabel(rssi: discovery.rssi) }
                        Picker("Pilote", selection: $driverID) {
                            Text("À choisir").tag("")
                            ForEach(model.engine.drivers) { Text($0.name).tag($0.id) }
                        }
                        .disabled(device != nil)
                    } footer: {
                        if device == nil { Text("L'appareil clignotera deux fois : vous saurez si c'est le vôtre ou celui du voisin.") }
                    }
                    if let device {
                        let link = model.bridge.links[device.id] ?? .disconnected
                        Section {
                            LabeledContent("État", value: blinking ? "Clignote…" : link.label)
                            Button("Faire clignoter", systemImage: "lightbulb.max") { Task { await blink() } }.disabled(link != .ready || blinking)
                            Button("Ce n'est pas le bon", systemImage: "xmark", role: .destructive) {
                                model.devices.remove(device.id)
                                dismiss()
                            }
                        }
                        Section("Nom dans l'app") { TextField("Nom", text: $name) }
                        Section("Icône") { IconPicker(selection: $icon) }
                    } else {
                        Button("Appairer et faire clignoter") { model.devices.add(discovery, driverID: driverID) }.disabled(driverID.isEmpty)
                    }
                }
                .themedRows()
            }
            .themedBackground()
            .navigationTitle("Appairer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if device == nil { Button("Annuler", systemImage: "xmark") { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if let device {
                        Button("Terminer", systemImage: "checkmark") {
                            model.devices.rename(device.id, to: name)
                            model.devices.setIcon(device.id, icon)
                            dismiss()
                        }
                    }
                }
            }
            .onAppear { driverID = model.engine.match(discovery)?.driverId ?? "" }
            .onChange(of: device?.id) {
                guard let device else { return }
                name = device.name
                icon = model.devices.icon(device)
            }
            .task(id: model.bridge.links[discovery.id] == .ready) {
                if device != nil, model.bridge.links[discovery.id] == .ready { await blink() }
            }
        }
    }

    private func blink() async {
        blinking = true
        await model.devices.blink(discovery.id)
        blinking = false
    }
}

struct IconPicker: View {
    @Binding var selection: String
    var theme = ThemeManager()

    static let icons: [(symbol: String, name: String)] = [
        ("lightbulb.led.wide.fill", "Barre lumineuse"), ("light.strip.2.fill", "Ruban LED"), ("lightbulb.fill", "Ampoule"),
        ("lightbulb.led.fill", "Ampoule LED"), ("lightbulb.2.fill", "Plusieurs ampoules"), ("lamp.desk.fill", "Lampe de bureau"),
        ("lamp.table.fill", "Lampe de table"), ("lamp.floor.fill", "Lampadaire"), ("lamp.ceiling.fill", "Plafonnier"),
        ("light.recessed.fill", "Spot"), ("chandelier.fill", "Lustre"), ("light.panel.fill", "Panneau"),
        ("tv.fill", "Télévision"), ("desktopcomputer", "Ordinateur"), ("gamecontroller.fill", "Jeux"),
        ("bed.double.fill", "Chambre"), ("sofa.fill", "Salon"), ("house.fill", "Maison"),
    ]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 48))], spacing: 10) {
            ForEach(Self.icons, id: \.symbol) { icon in
                let selected = selection == icon.symbol
                Button { selection = icon.symbol } label: {
                    Image(systemName: icon.symbol).font(.title3).frame(width: 48, height: 48)
                        .foregroundStyle(selected ? theme.onAccent : .primary)
                        .background(selected ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.primary.opacity(0.08)), in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(icon.name)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}
