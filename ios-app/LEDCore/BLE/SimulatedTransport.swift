#if targetEnvironment(simulator)
import Foundation

/// Le simulateur n'a pas de Bluetooth : trois appareils fictifs permettent d'y parcourir l'interface.
/// N'existe pas dans l'app installée sur un iPhone.
final class SimulatedTransport: BLETransport {
    var onEvent: ((BLEEvent) -> Void)?

    /// Annonces relevées sur le matériel, adresses remplacées.
    static let devices = [
        Discovery(id: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!, name: "MELK-OC21   F2", rssi: -56, serviceUUIDs: []),
        strip(2, rssi: -51), strip(3, rssi: -63),
    ]
    private static func strip(_ n: UInt8, rssi: Int) -> Discovery {
        Discovery(
            id: UUID(uuidString: "00000000-0000-4000-8000-00000000000\(n)")!, name: "LEDnetWF02003300000\(n)", rssi: rssi, serviceUUIDs: [],
            manufacturerData: [0, 90, 84, 5, 2, 0, 0, 0, 0, n, 0, 51, 30, 10, 1, 16, 36, 97, 35, 1, 254, 0, 255, 0, 10, 0, 15, 0, 0]
        )
    }

    private func later(_ milliseconds: Int, _ event: BLEEvent) {
        Task {
            try? await Task.sleep(for: .milliseconds(milliseconds))
            onEvent?(event)
        }
    }

    func start() { later(0, .availability(.ready)) }
    func setScanning(_ scanning: Bool) { if scanning { Self.devices.forEach { later(300, .discovered($0)) } } }
    func connect(_ id: UUID) {
        later(200, .connected(id, id == Self.devices[0].id ? [
            GATTCharacteristic(service: "FFF0", uuid: "FFF4", properties: ["notify"]),
            GATTCharacteristic(service: "FFF0", uuid: "FFF3", properties: ["read", "writeWithoutResponse"]),
        ] : [
            GATTCharacteristic(service: "FE00", uuid: "FF22", properties: ["read", "writeWithoutResponse", "notify"]),
            GATTCharacteristic(service: "FE00", uuid: "FF11", properties: ["writeWithoutResponse"]),
            GATTCharacteristic(service: "FFFF", uuid: "FF02", properties: ["read", "notify"]),
            GATTCharacteristic(service: "FFFF", uuid: "FF01", properties: ["write", "writeWithoutResponse"]),
        ]))
    }
    func disconnect(_ id: UUID) { later(0, .disconnected(id, error: nil)) }
    func subscribe(_ id: UUID, characteristic: String, enabled: Bool) {
        later(10, .subscribed(id, characteristic: characteristic, enabled: enabled, error: nil))
    }
    func read(_ id: UUID, characteristic: String) { later(20, .received(id, characteristic: characteristic, [0x00])) }
    func readRSSI(_ id: UUID) { later(5, .rssi(id, Int.random(in: -62 ... -50))) }
    func write(_ bytes: [UInt8], to id: UUID, characteristic: String, withResponse: Bool) {
        later(withResponse ? 25 : 3, .written(id, error: nil))
        // Accusé fictif : assez pour alimenter le sniffer, ignoré par le pilote.
        if characteristic == "FF01" { later(40, .received(id, characteristic: "FF02", [0x04] + bytes.dropFirst().prefix(7))) }
    }
}
#endif
