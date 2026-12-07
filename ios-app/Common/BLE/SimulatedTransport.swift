#if targetEnvironment(simulator)
import Foundation

/// Le simulateur n'a pas de Bluetooth : des appareils fictifs permettent d'y parcourir l'interface.
/// N'existe pas dans l'app installée sur un iPhone.
final class SimulatedTransport: BLETransport {
    var onEvent: ((BLEEvent) -> Void)?

    #if os(watchOS)
    /// Comme en vrai, la montre ne donne pas les mêmes identifiants que l'iPhone.
    private static let prefix = "10000000"
    #else
    private static let prefix = "00000000"
    #endif

    /// Annonces relevées sur le matériel, adresses remplacées.
    static let devices = [
        Discovery(id: UUID(uuidString: "\(prefix)-0000-4000-8000-000000000001")!, name: "MELK-OC21   F2", rssi: -56, serviceUUIDs: []),
        strip(2, rssi: -51), strip(3, rssi: -63),
        // Ceux du voisin.
        strip(4, rssi: -88), strip(5, rssi: -74),
        Discovery(id: UUID(uuidString: "\(prefix)-0000-4000-8000-000000000006")!, name: "Casque", rssi: -60, serviceUUIDs: []),
    ]
    /// Le premier ruban garde un horaire unique du 4 octobre 2025 à 16:58.
    private var tables: [UUID: [UInt8]] = [devices[1].id: [0xf0, 25, 10, 4, 16, 58, 0, 0, 0, 0, 0, 0, 0, 0xf0] + Array(repeating: [0x0f] + Array(repeating: 0, count: 13), count: 5).flatMap(\.self)]
    private var clocks: [UUID: [UInt8]] = [:]
    private static func strip(_ n: UInt8, rssi: Int) -> Discovery {
        Discovery(
            id: UUID(uuidString: "\(prefix)-0000-4000-8000-00000000000\(n)")!, name: "LEDnetWF02003300000\(n)", rssi: rssi, serviceUUIDs: [],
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
    func connect(_ id: UUID, service: String?) {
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
    func mtu(_ id: UUID) -> Int? { 247 }
    func readRSSI(_ id: UUID) { later(5, .rssi(id, (Self.devices.first { $0.id == id }?.rssi ?? -60) + Int.random(in: -3 ... 3))) }
    func write(_ bytes: [UInt8], to id: UUID, characteristic: String, withResponse: Bool) {
        later(withResponse ? 25 : 3, .written(id, error: nil))
        guard characteristic == "FF01", bytes.count > 9 else { return }
        // Le ruban fictif retient son heure et ses horaires, et les renvoie comme un vrai.
        switch (bytes[7], bytes[8]) {
        case (0x0b, 0x10): clocks[id] = Array(bytes[9..<17])
        case (0x0b, 0x21): tables[id] = Array(bytes[9..<93])
        case (0x0a, 0x11): if let clock = clocks[id] { reply(id, [0x0f, 0x11] + clock + [0]) }
        case (0x0a, 0x22): reply(id, [0x0f, 0x22] + (tables[id] ?? Array(repeating: [0x0f] + Array(repeating: 0, count: 13), count: 6).flatMap(\.self)) + [0])
        default: later(40, .received(id, characteristic: "FF02", [0x04] + bytes.dropFirst().prefix(7)))
        }
    }

    private func reply(_ id: UUID, _ payload: [UInt8]) {
        let sealed = payload + [payload.reduce(0, &+)], hex = sealed.map { String(format: "%02X", $0) }.joined()
        later(40, .received(id, characteristic: "FF02", [4, 1, 0x80, 0, 0, 0, 0, 0x0a] + Array("{\"code\":0,\"payload\":\"\(hex)\"}".utf8)))
    }
}
#endif
