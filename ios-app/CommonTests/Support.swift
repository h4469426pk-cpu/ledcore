import Foundation
@testable import LEDCore

func resource(_ name: String, _ type: String) throws -> Data {
    try Data(contentsOf: Bundle.main.url(forResource: name, withExtension: type)!)
}

func driverStore(_ directory: URL = temporaryDirectory()) throws -> DriverStore {
    try DriverStore(directory: directory, core: resource("core", "js"), builtins: resource("drivers", "json"))
}

func temporaryDirectory() -> URL { .temporaryDirectory.appending(path: UUID().uuidString) }

func temporaryDefaults() -> UserDefaults { UserDefaults(suiteName: UUID().uuidString)! }

/// Attend qu'une condition devienne vraie, 3 s au plus.
func eventually(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<300 {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}

final class FakeTransport: BLETransport {
    var onEvent: ((BLEEvent) -> Void)?
    var services = [
        // Relevé sur la barre et les rubans.
        GATTCharacteristic(service: "FFF0", uuid: "FFF3", properties: ["read", "writeWithoutResponse"]),
        GATTCharacteristic(service: "FFF0", uuid: "FFF4", properties: ["notify"]),
        GATTCharacteristic(service: "FFFF", uuid: "FF01", properties: ["write", "writeWithoutResponse"]),
        GATTCharacteristic(service: "FFFF", uuid: "FF02", properties: ["notify"]),
    ]
    var answersWrites = true
    var acceptsConnections = true
    /// Hors de portée : iOS attend sans rien signaler.
    var absent: Set<UUID> = []
    var availability = BLEAvailability.ready
    private(set) var scans = 0
    private(set) var writes: [(id: UUID, hex: String, characteristic: String, withResponse: Bool)] = []
    private(set) var connections: [UUID] = []
    private(set) var disconnections: [UUID] = []

    func start() { onEvent?(.availability(availability)) }
    func setScanning(_ scanning: Bool) { if scanning { scans += 1 } }
    func connect(_ id: UUID, service: String?) {
        connections.append(id)
        if absent.contains(id) { return }
        onEvent?(acceptsConnections ? .connected(id, services) : .disconnected(id, error: "refusé"))
    }
    func disconnect(_ id: UUID) {
        disconnections.append(id)
        onEvent?(.disconnected(id, error: nil))
    }
    func subscribe(_ id: UUID, characteristic: String, enabled: Bool) {
        onEvent?(.subscribed(id, characteristic: characteristic, enabled: enabled, error: nil))
    }
    func read(_ id: UUID, characteristic: String) { onEvent?(.received(id, characteristic: characteristic, [0x2a])) }
    func mtu(_ id: UUID) -> Int? { 185 }
    func readRSSI(_ id: UUID) { onEvent?(.rssi(id, -50)) }
    func write(_ bytes: [UInt8], to id: UUID, characteristic: String, withResponse: Bool) {
        writes.append((id, bytes.hex, characteristic, withResponse))
        if answersWrites { onEvent?(.written(id, error: nil)) }
    }
    func hex(_ id: UUID) -> [String] { writes.filter { $0.id == id }.map(\.hex) }
}
