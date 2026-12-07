import Foundation
import Observation

nonisolated struct SavedDevice: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var name: String
    var driverID: String
    var mac: String?
    /// État tenu par le cœur JS.
    var state: JSONValue?
}

/// Relie les appareils enregistrés, le cœur JS (quoi envoyer) et le Bluetooth (comment l'envoyer).
@Observable
final class DeviceController {
    private(set) var devices: [SavedDevice]
    let engine: CoreEngine
    let bridge: BLEBridge

    @ObservationIgnored private let log: LogStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    private static let key = "devices"

    init(engine: CoreEngine, bridge: BLEBridge, log: LogStore, defaults: UserDefaults = .standard) {
        self.engine = engine
        self.bridge = bridge
        self.log = log
        self.defaults = defaults
        devices = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([SavedDevice].self, from: $0) } ?? []
        bridge.onReady = { [weak self] id in
            _ = try? self?.send(["type": "connect", "now": Self.now], to: id)
        }
        bridge.onReceive = { [weak self] id, characteristic, bytes in
            // Le Labo peut écouter d'autres canaux : le pilote ne connaît que le sien.
            guard let self, let device = device(id), driver(device.driverID)?.gatt.notify == characteristic else { return }
            receive(bytes, from: id)
        }
    }

    static var now: JSONValue { .number((Date.now.timeIntervalSince1970 * 1000).rounded()) }

    func driver(_ id: String) -> DriverInfo? { engine.drivers.first { $0.id == id } }
    func device(_ id: UUID) -> SavedDevice? { devices.first { $0.id == id } }

    func connectAll() { devices.forEach { connect($0) } }

    func add(_ discovery: Discovery, driverID: String) {
        let device = SavedDevice(
            id: discovery.id, name: discovery.name ?? driver(driverID)?.name ?? "Appareil",
            driverID: driverID, mac: engine.match(discovery)?.mac
        )
        devices.removeAll { $0.id == device.id }
        devices.append(device)
        save()
        connect(device)
    }

    func remove(_ id: UUID) {
        bridge.disconnect(id)
        devices.removeAll { $0.id == id }
        save()
    }

    func rename(_ id: UUID, to name: String) {
        guard let index = devices.firstIndex(where: { $0.id == id }), !name.isEmpty else { return }
        devices[index].name = name
        save()
    }

    func connect(_ device: SavedDevice) {
        guard let driver = driver(device.driverID) else {
            log.add(.error, device: device.id, "Pilote \(device.driverID) absent du cœur actif")
            return
        }
        bridge.connect(device.id, driver: driver)
    }

    /// Renvoie les écritures mises en file.
    @discardableResult
    func send(_ command: JSONValue, to id: UUID) throws -> [CoreWrite] {
        guard let index = devices.firstIndex(where: { $0.id == id }) else {
            throw BLEBridge.Failure(message: "Appareil inconnu")
        }
        do {
            let result = try engine.encode(driver: devices[index].driverID, state: devices[index].state, command: command)
            // D'abord la file : si l'appareil est absent, l'état affiché ne doit pas changer.
            try bridge.enqueue(result.writes, to: id)
            devices[index].state = result.state
            scheduleSave()
            return result.writes
        } catch {
            log.add(.error, device: id, error.localizedDescription)
            throw error
        }
    }

    private func receive(_ bytes: [UInt8], from id: UUID) {
        guard let index = devices.firstIndex(where: { $0.id == id }) else { return }
        do {
            guard let state = try engine.decode(driver: devices[index].driverID, state: devices[index].state, bytes: bytes)
            else { return }
            devices[index].state = state
            scheduleSave()
        } catch {
            log.add(.error, device: id, error.localizedDescription)
        }
    }

    /// Un curseur de couleur change l'état des dizaines de fois par seconde : on regroupe.
    private func scheduleSave() {
        guard pendingSave == nil else { return }
        pendingSave = Task {
            try? await Task.sleep(for: .milliseconds(500))
            save()
        }
    }

    func save() {
        pendingSave?.cancel()
        pendingSave = nil
        if let data = try? JSONEncoder().encode(devices) { defaults.set(data, forKey: Self.key) }
    }
}
