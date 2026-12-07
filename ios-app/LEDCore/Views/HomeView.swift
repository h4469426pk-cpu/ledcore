import SwiftUI

/// Écran provisoire du Jalon 2 : trouver les appareils, appairer le Mac, ouvrir le banc d'essai.
struct HomeView: View {
    let model: AppModel
    @State private var showAll = false

    var body: some View {
        NavigationStack {
            List {
                bluetoothNotice
                Section("Mes appareils") {
                    if model.devices.devices.isEmpty { Text("Aucun appareil. Lancez une recherche.").foregroundStyle(.secondary) }
                    ForEach(model.devices.devices) { device in
                        NavigationLink {
                            TestBenchView(model: model, id: device.id)
                        } label: {
                            LabeledContent(device.name, value: (model.bridge.links[device.id] ?? .disconnected).label)
                        }
                    }
                    .onDelete { offsets in offsets.map { model.devices.devices[$0].id }.forEach(model.devices.remove) }
                }
                scanSection
                ServerSection(server: model.server, engine: model.engine)
                Section("Journal") {
                    NavigationLink("Voir les trames") { LogView(log: model.log) }
                }
            }
            .navigationTitle("LEDCore")
        }
    }

    @ViewBuilder private var bluetoothNotice: some View {
        switch model.bridge.availability {
        case .poweredOff: Section { Label("Le Bluetooth est éteint.", systemImage: "exclamationmark.triangle") }
        case .unauthorized:
            Section { Label("Autorisez le Bluetooth dans Réglages > Apps > LEDCore.", systemImage: "exclamationmark.triangle") }
        case .unsupported:
            Section { Label("Pas de Bluetooth dans le simulateur : utilisez un iPhone.", systemImage: "exclamationmark.triangle") }
        default: EmptyView()
        }
    }

    private var scanSection: some View {
        Section {
            Button(model.bridge.isScanning ? "Arrêter la recherche" : "Rechercher des appareils") {
                model.bridge.setScanning(!model.bridge.isScanning)
            }
            .disabled(model.bridge.availability != .ready)
            if !model.bridge.discoveries.isEmpty { Toggle("Afficher les appareils non reconnus", isOn: $showAll) }
            ForEach(found, id: \.discovery.id) { item in
                Menu {
                    ForEach(model.engine.drivers) { driver in
                        Button(driver.id == item.match?.driverId ? "\(driver.name) (suggéré)" : driver.name) {
                            model.bridge.setScanning(false)
                            model.devices.add(item.discovery, driverID: driver.id)
                        }
                    }
                } label: {
                    VStack(alignment: .leading) {
                        Text(item.discovery.name ?? "Sans nom")
                        Text(item.detail).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("Recherche")
        } footer: {
            Text("Touchez un appareil pour choisir son pilote. La barre est sans doute celle dont le signal est le plus fort quand l'iPhone est posé contre elle.")
        }
    }

    private struct Found {
        var discovery: Discovery
        var match: DriverMatch?
        var detail: String {
            [match.map { $0.confidence == "certain" ? "Reconnu" : "À confirmer" }, match?.mac, "\(discovery.rssi) dBm"]
                .compactMap(\.self).joined(separator: " · ")
        }
    }

    /// Classés par tranches de 10 dBm, puis par identifiant : la liste ne saute pas à chaque annonce.
    private var found: [Found] {
        let saved = Set(model.devices.devices.map(\.id))
        return model.bridge.discoveries.values
            .filter { !saved.contains($0.id) }
            .map { Found(discovery: $0, match: model.engine.match($0)) }
            .filter { showAll || $0.match != nil }
            .sorted { ($1.discovery.rssi / 10, $0.discovery.id.uuidString) < ($0.discovery.rssi / 10, $1.discovery.id.uuidString) }
    }
}

extension BLEBridge.Link {
    var label: String {
        switch self {
        case .disconnected: "Déconnecté"
        case .connecting: "Connexion…"
        case .ready: "Connecté"
        case .retrying(let attempt): "Nouvel essai (\(attempt))"
        case .failed(let reason): reason
        }
    }
}

private struct ServerSection: View {
    @Bindable var server: HotReloadClient
    let engine: CoreEngine
    @State private var code = ""
    @State private var problem: String?

    var body: some View {
        Section {
            LabeledContent("État", value: label)
            LabeledContent("Cœur", value: engine.active.map { String($0.sha256.prefix(12)) } ?? "embarqué dans l'app")
            if server.pairing == nil {
                TextField("Code d'appairage", text: $code)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .monospaced()
                Button("Appairer") {
                    do {
                        try server.pair(code)
                        code = ""
                        problem = nil
                    } catch { problem = error.localizedDescription }
                }
                .disabled(code.isEmpty)
            } else {
                Button("Forcer la synchronisation") { server.restart(force: true) }
                Button("Oublier ce Mac", role: .destructive) { server.unpair() }
            }
            TextField("Adresse manuelle (facultatif)", text: $server.manualAddress)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit { server.restart() }
            if let text = problem ?? engine.lastProblem ?? server.serverError { Text(text).foregroundStyle(.red) }
        } header: {
            Text("Mac")
        }
    }

    private var label: String {
        switch server.status {
        case .stopped: "Arrêté"
        case .notPaired: "Non appairé"
        case .searching: "Recherche…"
        case .connected(let host): "Connecté à \(host)"
        case .failed(let reason): reason
        }
    }
}

struct LogView: View {
    let log: LogStore

    var body: some View {
        List(log.entries.reversed()) { entry in
            VStack(alignment: .leading) {
                Text("\(entry.date.formatted(.dateTime.hour().minute().second().secondFraction(.fractional(3)))) \(entry.kind.rawValue)")
                    .font(.caption).foregroundStyle(.secondary)
                Text(entry.text).font(.footnote.monospaced()).textSelection(.enabled)
            }
        }
        .navigationTitle("Journal")
    }
}
