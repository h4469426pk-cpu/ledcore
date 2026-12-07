import Foundation
import Observation

/// Liste de l'onglet Appareils. L'ordre est calculé par `sort()` et par rien d'autre :
/// les valeurs se mettent à jour, les lignes ne bougent jamais sous le doigt.
@Observable
final class SignalBoard {
    private(set) var paired: [UUID] = []
    private(set) var found: [Discovery] = []
    private(set) var signals: [UUID: Int] = [:]
    private(set) var isSorted = false

    @ObservationIgnored private let devices: DeviceController

    init(devices: DeviceController) { self.devices = devices }

    /// Du signal le plus fort au plus faible, les appareils muets à la fin.
    func sort() {
        read()
        let strength = { (id: UUID) in self.signals[id] ?? -999 }
        paired = devices.devices.map(\.id).sorted { strength($0) > strength($1) }
        found = heard.sorted { $0.rssi > $1.rssi }
        isSorted = true
    }

    /// Met les valeurs à jour sur place. Un appareil entendu depuis le tri s'ajoute à la fin.
    func refresh() {
        read()
        let saved = Set(devices.devices.map(\.id))
        paired.removeAll { !saved.contains($0) }
        paired += devices.devices.map(\.id).filter { !paired.contains($0) }
        guard isSorted else { return }
        found.removeAll { saved.contains($0.id) }
        for discovery in heard.sorted(by: { $0.rssi > $1.rssi }) {
            if let index = found.firstIndex(where: { $0.id == discovery.id }) { found[index] = discovery } else { found.append(discovery) }
        }
    }

    private var heard: [Discovery] {
        let saved = Set(devices.devices.map(\.id))
        return devices.bridge.discoveries.values.filter { !saved.contains($0.id) }
    }

    private func read() {
        for (id, discovery) in devices.bridge.discoveries { signals[id] = discovery.rssi }
        for device in devices.devices { signals[device.id] = devices.signal(device.id) ?? signals[device.id] }
    }
}
