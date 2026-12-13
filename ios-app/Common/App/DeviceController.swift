import Foundation
import Observation

nonisolated struct SavedDevice: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    /// Nom donné dans l'app. Le nom Bluetooth de l'appareil n'est jamais modifié.
    var name: String
    var hardwareName: String?
    /// SF Symbol choisi ; nil = celui du pilote.
    var icon: String?
    var driverID: String
    var mac: String?
    /// État tenu par le pilote JS.
    var state: JSONValue?
    /// Étalonnage des couleurs, pour rendre comme les autres lampes. nil = aucune correction.
    var calibration: ColorCalibration?
}

/// Pourcentages par canal : `white` dose chaque canal, `red`, `green` et `blue` disent ce qu'allume chaque primaire.
nonisolated struct ColorCalibration: Codable, Equatable, Sendable {
    enum Reference: String, CaseIterable, Identifiable {
        case white = "Blanc", red = "Rouge", green = "Vert", blue = "Bleu"
        var id: Self { self }
        var key: WritableKeyPath<ColorCalibration, RGBColor> {
            switch self { case .white: \.white; case .red: \.red; case .green: \.green; case .blue: \.blue }
        }
    }

    var white = RGBColor(r: 100, g: 100, b: 100)
    var red = RGBColor(r: 100, g: 0, b: 0)
    var green = RGBColor(r: 0, g: 100, b: 0)
    var blue = RGBColor(r: 0, g: 0, b: 100)

    static let neutral = ColorCalibration()

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Premier format, gains seuls : ils deviennent le réglage du blanc.
        let gains = try? RGBColor(from: decoder)
        white = try c.decodeIfPresent(RGBColor.self, forKey: .white) ?? gains ?? Self.neutral.white
        red = try c.decodeIfPresent(RGBColor.self, forKey: .red) ?? Self.neutral.red
        green = try c.decodeIfPresent(RGBColor.self, forKey: .green) ?? Self.neutral.green
        blue = try c.decodeIfPresent(RGBColor.self, forKey: .blue) ?? Self.neutral.blue
    }

    /// Rapproche le réglage `reference` de la teinte mesurée par la caméra : `target` sur une lampe de référence,
    /// `measured` sur celle-ci, même couleur d'essai. La teinte seulement : l'exposition de la caméra varie.
    func matching(_ reference: Reference, target: RGBColor, measured: RGBColor) -> ColorCalibration {
        let shares = { (c: RGBColor) -> [Double] in
            let top = max(c.r, c.g, c.b, 1)
            return [c.r / top, c.g / top, c.b / top]
        }
        let want = shares(target), seen = shares(measured), now = self[keyPath: reference.key]
        // Un canal allumé est dosé ; un canal éteint ne peut qu'être ajouté.
        var next = zip([now.r, now.g, now.b], zip(want, seen)).map { value, pair in
            value > 0 ? value * pair.0 / max(pair.1, 0.05) : max(0, (pair.0 - pair.1) * 100)
        }
        if let top = next.max(), top > 100 { next = next.map { $0 * 100 / top } }
        var copy = self
        copy[keyPath: reference.key] = RGBColor(r: next[0], g: next[1], b: next[2]).rounded
        return copy
    }

    var json: JSONValue {
        let channel = { (c: RGBColor) -> JSONValue in ["r": .number(c.r), "g": .number(c.g), "b": .number(c.b)] }
        return ["white": channel(white), "red": channel(red), "green": channel(green), "blue": channel(blue)]
    }
}

/// Relie les appareils enregistrés, le cœur JS (quoi envoyer) et le Bluetooth (comment l'envoyer).
@Observable
final class DeviceController {
    private(set) var devices: [SavedDevice]
    let engine: CoreEngine
    let bridge: BLEBridge

    @ObservationIgnored var onSave: () -> Void = {}
    @ObservationIgnored private let log: LogStore
    @ObservationIgnored private let defaults: UserDefaults
    /// Déconnectés à la main : revenir dans l'app ne les reconnecte pas.
    @ObservationIgnored private var released: Set<UUID> = []
    /// Dernier ordre donné ici, ou dernier état annoncé par l'appareil.
    @ObservationIgnored private(set) var changes: [UUID: Double] = [:]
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
            // Le Laboratoire peut écouter d'autres canaux : le pilote ne connaît que le sien.
            guard let self, let device = device(id), driver(device.driverID)?.gatt.notify == characteristic else { return }
            receive(bytes, from: id)
        }
    }

    static var now: JSONValue { .number((Date.now.timeIntervalSince1970 * 1000).rounded()) }

    func driver(_ id: String) -> DriverInfo? { engine.drivers.first { $0.id == id } }
    func device(_ id: UUID) -> SavedDevice? { devices.first { $0.id == id } }

    func connectAll() { devices.filter { !released.contains($0.id) }.forEach { connect($0) } }

    /// Après une modification des pilotes : nouveaux canaux, ou pilote disparu.
    func driversChanged() {
        for device in devices where driver(device.driverID) == nil { bridge.disconnect(device.id) }
        connectAll()
    }

    func disconnect(_ id: UUID) {
        released.insert(id)
        bridge.disconnect(id)
    }

    func add(_ discovery: Discovery, driverID: String) {
        let device = SavedDevice(
            id: discovery.id, name: driver(driverID)?.name ?? discovery.name ?? "Appareil",
            hardwareName: discovery.name, driverID: driverID, mac: engine.match(discovery)?.mac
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

    /// Liste reçue de l'iPhone, sur la montre.
    func replace(_ list: [SavedDevice]) {
        for device in devices where !list.contains(where: { $0.id == device.id && $0.driverID == device.driverID }) { bridge.disconnect(device.id) }
        guard list != devices else { return }
        devices = list
        save()
    }

    /// État transmis par l'autre appareil, iPhone ou montre, qui vient de piloter ces LED.
    func adopt(_ states: [UUID: JSONValue]) {
        for index in devices.indices { if let state = states[devices[index].id] { devices[index].state = state } }
        save()
    }

    func rename(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let index = devices.firstIndex(where: { $0.id == id }), !name.isEmpty else { return }
        devices[index].name = name
        save()
    }

    func setIcon(_ id: UUID, _ icon: String) {
        guard let index = devices.firstIndex(where: { $0.id == id }) else { return }
        devices[index].icon = icon
        save()
    }

    /// Repeint aussitôt une couleur ou un blanc fixe, pour juger à l'œil à côté des autres lampes.
    func setCalibration(_ id: UUID, _ gains: ColorCalibration?) {
        guard let index = devices.firstIndex(where: { $0.id == id }), devices[index].calibration != gains else { return }
        devices[index].calibration = gains
        scheduleSave()
        let light = LightState(devices[index].state)
        switch light.look {
        case .color, .white: if light.power == true, let look = light.commands.last { _ = try? send(look, to: id) }
        case .effect, .candle: break
        }
    }

    func icon(_ device: SavedDevice) -> String { device.icon ?? driver(device.driverID)?.icon ?? "lightbulb.led.fill" }

    /// Connecté : signal mesuré sur la liaison, car l'appareil ne s'annonce plus. Sinon, sa dernière annonce.
    func signal(_ id: UUID) -> Int? { bridge.links[id] == .ready ? bridge.metrics[id]?.rssi : bridge.discoveries[id]?.rssi }

    /// Pour reconnaître un appareil parmi d'autres. Finit allumé.
    func blink(_ id: UUID) async {
        for on in [false, true, false, true] {
            _ = try? send(["type": "power", "on": .bool(on)], to: id)
            try? await Task.sleep(for: .milliseconds(600))
        }
    }

    func connect(_ device: SavedDevice) {
        released.remove(device.id)
        guard let driver = driver(device.driverID) else {
            log.add(.error, device: device.id, "Pilote \(device.driverID) indisponible : \(engine.problems[device.driverID] ?? "absent de la base")")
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
            let result = try engine.encode(driver: devices[index].driverID, state: calibrated(devices[index]), command: command)
            // D'abord la file : si l'appareil est absent, l'état affiché ne doit pas changer.
            try bridge.enqueue(result.writes, to: id)
            devices[index].state = result.state
            // L'ouverture de session et l'heure ne disent rien de l'éclairage.
            if !["connect", "syncClock"].contains(command["type"]?.string) { changes[id] = Date.now.timeIntervalSince1970 }
            scheduleSave()
            return result.writes
        } catch {
            log.add(.error, device: id, error.localizedDescription)
            throw error
        }
    }

    /// L'étalonnage voyage dans l'état, refourni à chaque commande : le pilote applique toujours le réglage du moment.
    private func calibrated(_ device: SavedDevice) -> JSONValue? {
        guard let state = device.state, device.calibration != nil || state["calibration"] != nil else { return device.state }
        return state.setting("calibration", device.calibration?.json ?? .null)
    }

    private func receive(_ bytes: [UInt8], from id: UUID) {
        guard let index = devices.firstIndex(where: { $0.id == id }) else { return }
        do {
            guard let state = try engine.decode(driver: devices[index].driverID, state: devices[index].state, bytes: bytes)
            else { return }
            devices[index].state = state
            changes[id] = Date.now.timeIntervalSince1970
            scheduleSave()
            purge(id, state)
        } catch {
            log.add(.error, device: id, error.localizedDescription)
        }
    }

    /// Horaires uniques que le cœur juge passés : effacés de la mémoire de l'appareil.
    private func purge(_ id: UUID, _ state: JSONValue) {
        guard let expired = state["expiredSchedules"]?.decoded([DeviceSchedule].self), !expired.isEmpty,
              (try? send(["type": "purgeSchedules"], to: id)) != nil else { return }
        for schedule in expired { log.add(.info, device: id, "Horaire passé supprimé : \(schedule.time), \(schedule.recurrence)") }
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
        onSave()
    }
}
