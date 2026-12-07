import SwiftUI

/// Appareils enregistrés et recherche de nouveaux.
struct DevicesView: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var showAll = false
    @State private var renaming: SavedDevice?
    @State private var name = ""

    var body: some View {
        NavigationStack {
            List {
                Section("Mes appareils") {
                    if model.devices.devices.isEmpty { Text("Aucun appareil enregistré.").foregroundStyle(.secondary) }
                    ForEach(model.devices.devices) { device in
                        row(device)
                    }
                }
                Section {
                    BluetoothNotice(availability: model.bridge.availability)
                    Button(model.bridge.isScanning ? "Arrêter la recherche" : "Rechercher des appareils", systemImage: "dot.radiowaves.left.and.right") {
                        model.bridge.setScanning(!model.bridge.isScanning)
                    }
                    .disabled(model.bridge.availability != .ready)
                    if !model.bridge.discoveries.isEmpty { Toggle("Afficher les appareils non reconnus", isOn: $showAll) }
                    ForEach(found, id: \.discovery.id) { item in
                        Menu {
                            ForEach(model.engine.drivers) { driver in
                                Button(driver.id == item.match?.driverId ? "\(driver.name) (suggéré)" : driver.name) {
                                    model.devices.add(item.discovery, driverID: driver.id)
                                }
                            }
                        } label: {
                            DiscoveryLabel(discovery: item.discovery, match: item.match)
                        }
                        .tint(.primary)
                    }
                } header: {
                    Text("Ajouter")
                } footer: {
                    Text("Touchez un appareil trouvé pour choisir son pilote.")
                }
            }
            .navigationTitle("Appareils")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK", systemImage: "checkmark") { dismiss() } } }
            .alert("Renommer", isPresented: Binding { renaming != nil } set: { if !$0 { renaming = nil } }, presenting: renaming) { device in
                TextField("Nom", text: $name)
                Button("Enregistrer") { model.devices.rename(device.id, to: name.trimmingCharacters(in: .whitespaces)) }
                Button("Annuler", role: .cancel) {}
            }
        }
        .onDisappear { model.bridge.setScanning(false) }
    }

    private func row(_ device: SavedDevice) -> some View {
        Menu {
            Button("Renommer", systemImage: "pencil") {
                name = device.name
                renaming = device
            }
            Button("Reconnecter", systemImage: "arrow.clockwise") { model.devices.connect(device) }
            Button("Oublier", systemImage: "trash", role: .destructive) { model.devices.remove(device.id) }
        } label: {
            VStack(alignment: .leading) {
                Text(device.name)
                Text("\(model.devices.driver(device.driverID)?.name ?? device.driverID) · \((model.bridge.links[device.id] ?? .disconnected).label)")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .tint(.primary)
    }

    private var found: [(discovery: Discovery, match: DriverMatch?)] {
        let saved = Set(model.devices.devices.map(\.id))
        return model.bridge.discoveries.values.byProximity
            .filter { !saved.contains($0.id) }
            .map { ($0, model.engine.match($0)) }
            .filter { showAll || $0.1 != nil }
    }
}

struct DiscoveryLabel: View {
    let discovery: Discovery
    let match: DriverMatch?

    var body: some View {
        VStack(alignment: .leading) {
            Text(discovery.name ?? "Sans nom")
            Text([match.map { $0.confidence == "certain" ? "Reconnu" : "À confirmer" }, match?.mac, "\(discovery.rssi) dBm"]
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
