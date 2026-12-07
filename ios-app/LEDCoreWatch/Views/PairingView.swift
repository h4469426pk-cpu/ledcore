import SwiftUI
import WatchKit

/// watchOS donne ses propres identifiants Bluetooth : chaque appareil est à retrouver une fois depuis la montre.
struct PairingView: View {
    let model: AppModel
    /// `pairs` n'est pas observé.
    @State private var paired: Set<UUID> = []

    var body: some View {
        List {
            Group {
                Text("Associez vos LED pour les piloter quand l'iPhone est absent.").font(.caption2)
                ForEach(model.devices.devices) { device in
                    NavigationLink { NearbyView(model: model, device: device) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(device.name).font(.headline)
                            Label(paired.contains(device.id) ? "Associé" : "À associer", systemImage: paired.contains(device.id) ? "checkmark.circle.fill" : "circle.dashed").font(.caption2)
                        }
                    }
                    .swipeActions {
                        if paired.contains(device.id) {
                            Button("Dissocier", systemImage: "trash", role: .destructive) {
                                model.bridge.disconnect(device.id)
                                model.transport.pair(device.id, with: nil)
                                refresh()
                            }
                        }
                    }
                }
            }
            .themedRows()
        }
        .themedTitle("Sans iPhone")
        .onAppear(perform: refresh)
    }

    private func refresh() { paired = Set(model.transport.pairs.keys) }
}

private struct NearbyView: View {
    let model: AppModel
    let device: SavedDevice
    @State private var board: SignalBoard
    @State private var testing: UUID?
    /// Association à remettre si l'essai n'est pas confirmé.
    @State private var previous: UUID?
    /// A clignoté, reste à confirmer.
    @State private var candidate: UUID?
    @State private var isConfirming = false
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    init(model: AppModel, device: SavedDevice) {
        self.model = model
        self.device = device
        _board = State(initialValue: SignalBoard(devices: model.devices))
    }

    var body: some View {
        let named = board.found.filter { $0.name != nil }
        let likely = named.filter { discovery in model.engine.matches(discovery).contains { $0.driverId == device.driverID } }
        let others = named.filter { discovery in !likely.contains { $0.id == discovery.id } }
        List {
            Group {
                if let problem { Text(problem).font(.caption2).foregroundStyle(.orange) }
                switch model.bridge.availability {
                case .poweredOff: Text("Le Bluetooth de la montre est éteint.")
                case .unauthorized: Text("Autorisez le Bluetooth pour LEDCore dans les réglages de la montre.")
                default: if !board.isSorted { ProgressView("Recherche…") }
                }
                if board.isSorted {
                    Section {
                        ForEach(likely) { row($0) }
                    } footer: {
                        Text("Du plus proche au plus loin. Absent ? L'iPhone y est peut-être connecté : fermez LEDCore sur l'iPhone.")
                    }
                    if !others.isEmpty { Section("Autres appareils") { ForEach(others) { row($0) } } }
                }
            }
            .themedRows()
            .disabled(testing != nil)
        }
        .themedTitle(device.name)
        .task {
            model.bridge.start()
            model.bridge.setScanning(true)
            // Trié une seule fois : les lignes ne bougent plus sous le doigt.
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            board.sort()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if testing == nil { board.refresh() }
            }
        }
        .onDisappear {
            model.bridge.setScanning(false)
            if testing != nil { finish(with: previous) }
        }
        .confirmationDialog("« \(device.name) » a clignoté ?", isPresented: $isConfirming, titleVisibility: .visible) {
            Button("Oui, associer") {
                WKInterfaceDevice.current().play(.success)
                finish(with: candidate)
                dismiss()
            }
            Button("Non, un autre") {}
        }
        // « Non » ou croix. « Oui » associe de toute façon, quel que soit l'ordre des deux.
        .onChange(of: isConfirming) { if !isConfirming, testing != nil { finish(with: previous) } }
    }

    private func row(_ discovery: Discovery) -> some View {
        Button { Task { await test(discovery) } } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(discovery.name ?? "").font(.headline).lineLimit(2).minimumScaleFactor(0.7)
                    Text(isSame(discovery) ? "Adresse reconnue · \(discovery.rssi) dBm" : "\(discovery.rssi) dBm").font(.caption2)
                }
                Spacer(minLength: 0)
                if testing == discovery.id { ProgressView().frame(width: 24) }
            }
        }
    }

    private func isSame(_ discovery: Discovery) -> Bool {
        device.mac != nil && model.engine.matches(discovery).contains { $0.driverId == device.driverID && $0.mac == device.mac }
    }

    /// Fait clignoter l'appareil choisi : deux rubans voisins portent presque le même nom.
    private func test(_ discovery: Discovery) async {
        (testing, previous, problem) = (discovery.id, model.transport.pairs[device.id], nil)
        model.bridge.disconnect(device.id)
        model.transport.pair(device.id, with: discovery.id)
        model.devices.connect(device)
        for _ in 0..<60 where testing != nil && model.bridge.links[device.id] != .ready { try? await Task.sleep(for: .milliseconds(100)) }
        guard testing != nil else { return }
        guard model.bridge.links[device.id] == .ready else {
            problem = "Connexion impossible. L'iPhone y est peut-être connecté."
            return finish(with: previous)
        }
        await model.devices.blink(device.id)
        // Écran quitté entre-temps.
        if testing != nil { (candidate, isConfirming) = (discovery.id, true) }
    }

    private func finish(with local: UUID?) {
        testing = nil
        model.bridge.disconnect(device.id)
        model.transport.pair(device.id, with: local)
    }
}
