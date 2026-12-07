import Foundation
import Observation

/// Pilote un ou plusieurs appareils de modèles différents comme un seul éclairage.
@Observable
final class LightingController {
    struct Running: Equatable {
        var effect: SoftwareEffect
        var speed: Double
        var color: RGBColor
        var devices: [UUID]
    }

    /// Vide = tous les appareils.
    private(set) var selection: Set<UUID>
    private(set) var scenes: [LightScene]
    private(set) var running: Running?
    private(set) var problem: String?

    @ObservationIgnored private let devices: DeviceController
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let frameInterval: Duration
    @ObservationIgnored private var loop: Task<Void, Never>?
    /// Ce qu'il faut remettre quand l'effet s'arrête.
    @ObservationIgnored private var before: [UUID: [JSONValue]] = [:]

    init(devices: DeviceController, defaults: UserDefaults = .standard, frameInterval: Duration = .milliseconds(100)) {
        self.devices = devices
        self.defaults = defaults
        self.frameInterval = frameInterval
        func load<Value: Decodable>(_ key: String) -> Value? {
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
        }
        selection = load("selection") ?? []
        scenes = load("scenes") ?? []
    }

    private func store(_ value: some Encodable, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    // MARK: Groupe

    var targets: [SavedDevice] {
        let chosen = devices.devices.filter { selection.contains($0.id) }
        return chosen.isEmpty ? devices.devices : chosen
    }
    var ready: [SavedDevice] { targets.filter { devices.bridge.links[$0.id] == .ready } }
    var isEverything: Bool { targets.count == devices.devices.count }

    func selectAll() { select([]) }

    func toggle(_ id: UUID) {
        // Depuis « Tous », toucher un appareil l'isole.
        select(isEverything ? [id] : selection.symmetricDifference([id]))
    }

    private func select(_ ids: Set<UUID>) {
        let known = ids.intersection(devices.devices.map(\.id))
        selection = known.count == devices.devices.count ? [] : known
        store(selection, "selection")
    }

    /// Appareil dont les réglages s'affichent quand plusieurs sont choisis.
    var leader: LightState { LightState((ready.first ?? targets.first)?.state) }
    var isOn: Bool { ready.contains { LightState($0.state).power != false } }

    /// Première couleur visible, pour le mode Caméléon.
    var liveColor: RGBColor? { ready.lazy.compactMap { LightState($0.state).displayed }.first }

    // MARK: Commandes

    /// Envoie aux appareils connectés du groupe qui savent exécuter la commande.
    func send(_ command: JSONValue, driverID: String? = nil) {
        guard let type = command["type"]?.string else { return }
        // La luminosité se règle pendant un effet ; toute autre commande le remplace.
        if type != "brightness", command != ["type": "power", "on": true] { stopEffect(restore: false) }
        let able = ready.filter {
            (driverID == nil || $0.driverID == driverID) && devices.driver($0.driverID)?.commands.contains(type) == true
        }
        problem = able.isEmpty ? "Aucun appareil connecté ne peut exécuter cette commande." : nil
        for device in able { attempt([command], on: device.id) }
    }

    func send(_ color: RGBColor) {
        send(["type": "color", "r": .number(color.r), "g": .number(color.g), "b": .number(color.b)])
    }

    private func attempt(_ commands: [JSONValue], on id: UUID) {
        do { for command in commands { try devices.send(command, to: id) } }
        catch { problem = "\(devices.device(id)?.name ?? "Appareil") : \(error.localizedDescription)" }
    }

    // MARK: Effets logiciels

    func start(_ effect: SoftwareEffect, speed: Double = 50) {
        let color = running?.color ?? leader.displayed ?? .white
        // D'un effet à l'autre, l'état d'origine reste celui d'avant le premier.
        let original = before
        stopEffect(restore: false)
        let group = ready
        guard !group.isEmpty else { problem = "Aucun appareil connecté."; return }
        problem = nil
        before = Dictionary(uniqueKeysWithValues: group.map { ($0.id, original[$0.id] ?? LightState($0.state).commands) })
        running = Running(effect: effect, speed: speed, color: color, devices: group.map(\.id))
        loop = Task { [weak self, frameInterval] in
            var phase = 0.0, last = ContinuousClock.now
            while !Task.isCancelled {
                guard let self, let running else { return }
                let now = ContinuousClock.now
                phase += (now - last) / .seconds(1) / running.effect.period(speed: running.speed)
                last = now
                guard draw(running, phase) else { return }
                try? await Task.sleep(for: frameInterval)
            }
        }
    }

    private func draw(_ running: Running, _ phase: Double) -> Bool {
        do {
            for (index, id) in running.devices.enumerated() where devices.bridge.links[id] == .ready {
                let color = try devices.engine.render(
                    running.effect.id, phase: phase, rgb: running.color, index: index, count: running.devices.count
                )
                try devices.send(["type": "color", "r": .number(color.r), "g": .number(color.g), "b": .number(color.b)], to: id)
            }
            return true
        } catch {
            stopEffect(restore: false)
            problem = "Effet arrêté : \(error.localizedDescription)"
            return false
        }
    }

    func setSpeed(_ speed: Double) { running?.speed = speed }

    func stopEffect(restore: Bool = true) {
        loop?.cancel()
        loop = nil
        guard running != nil else { return }
        running = nil
        if restore {
            for (id, commands) in before where devices.bridge.links[id] == .ready { attempt(commands, on: id) }
        }
        before = [:]
    }

    // MARK: Scènes

    func saveScene(named name: String) {
        // Pendant un effet, l'état courant n'est qu'une image de l'animation.
        let states = targets.map { ($0.id, running == nil ? LightState($0.state).commands : before[$0.id] ?? LightState($0.state).commands) }
        scenes.append(LightScene(
            id: UUID(), name: name, symbol: "sparkles", devices: Dictionary(uniqueKeysWithValues: states),
            animation: running.map { .init(id: $0.effect.id, speed: $0.speed) }
        ))
        store(scenes, "scenes")
    }

    func deleteScene(_ id: UUID) {
        scenes.removeAll { $0.id == id }
        store(scenes, "scenes")
    }

    func activate(_ scene: LightScene) {
        stopEffect(restore: false)
        let wanted = scene.devices.isEmpty ? targets : devices.devices.filter { scene.devices[$0.id] != nil }
        let connected = wanted.filter { devices.bridge.links[$0.id] == .ready }
        guard !connected.isEmpty else { problem = "Aucun appareil de cette scène n'est connecté."; return }
        problem = nil
        for (index, device) in connected.enumerated() {
            attempt(scene.devices[device.id] ?? scene.cycle[index % scene.cycle.count], on: device.id)
        }
        guard let animation = scene.animation else { return }
        guard let effect = devices.engine.effects.first(where: { $0.id == animation.id }) else {
            problem = "Effet \(animation.id) absent du cœur actif."
            return
        }
        select(Set(wanted.map(\.id)))
        start(effect, speed: animation.speed)
    }
}
