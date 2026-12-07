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

    /// Appareils réglés par l'écran ouvert. nil = tous.
    private(set) var focus: Set<UUID>?
    private(set) var scenes: [LightScene]
    private(set) var favorites: [RGBColor]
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
        scenes = defaults.data(forKey: "scenes").flatMap { try? JSONDecoder().decode([LightScene].self, from: $0) } ?? []
        favorites = defaults.data(forKey: "favorites").flatMap { try? JSONDecoder().decode([RGBColor].self, from: $0) } ?? []
    }

    func toggleFavorite(_ color: RGBColor) {
        if favorites.contains(color) { favorites.removeAll { $0 == color } } else { favorites.append(color) }
        if let data = try? JSONEncoder().encode(favorites) { defaults.set(data, forKey: "favorites") }
    }

    /// Contenu reçu de l'iPhone, sur la montre.
    func replace(scenes: [LightScene], favorites: [RGBColor]) {
        if scenes != self.scenes {
            self.scenes = scenes
            storeScenes()
        }
        guard favorites != self.favorites else { return }
        self.favorites = favorites
        if let data = try? JSONEncoder().encode(favorites) { defaults.set(data, forKey: "favorites") }
    }

    private func storeScenes() {
        if let data = try? JSONEncoder().encode(scenes) { defaults.set(data, forKey: "scenes") }
    }

    // MARK: Appareils visés

    var targets: [SavedDevice] { members(focus) }
    var ready: [SavedDevice] { connected(targets) }

    private func members(_ ids: Set<UUID>?) -> [SavedDevice] {
        ids.map { ids in devices.devices.filter { ids.contains($0.id) } } ?? devices.devices
    }
    private func connected(_ devices: [SavedDevice]) -> [SavedDevice] { devices.filter { self.devices.bridge.links[$0.id] == .ready } }

    func setFocus(_ ids: Set<UUID>?) {
        focus = ids
        problem = nil
    }

    /// Appareil dont les réglages s'affichent quand plusieurs sont visés.
    var leader: LightState { LightState((ready.first ?? targets.first)?.state) }
    var isOn: Bool { ready.contains { LightState($0.state).isOn } }
    /// Effet logiciel joué par au moins un des appareils visés.
    var current: Running? { running.flatMap { running in targets.contains { running.devices.contains($0.id) } ? running : nil } }

    /// Première couleur visible, pour le mode Caméléon.
    var liveColor: RGBColor? { ready.lazy.map { LightState($0.state) }.filter(\.isOn).compactMap(\.displayed).first }

    // MARK: Commandes

    /// Envoie aux appareils connectés qui savent exécuter la commande ; sans `ids`, à ceux de l'écran ouvert.
    func send(_ command: JSONValue, driverID: String? = nil, to ids: Set<UUID>? = nil) {
        guard let type = command["type"]?.string else { return }
        let able = connected(ids == nil ? targets : members(ids)).filter {
            (driverID == nil || $0.driverID == driverID) && devices.driver($0.driverID)?.commands.contains(type) == true
        }
        problem = able.isEmpty ? "Aucun appareil connecté ne peut exécuter cette commande." : nil
        // La luminosité se règle pendant un effet ; toute autre commande le remplace.
        if type != "brightness", command != ["type": "power", "on": true] { leaveEffect(able.map(\.id)) }
        for device in able { attempt([command], on: device.id) }
    }

    func send(_ color: RGBColor) {
        send(["type": "color", "r": .number(color.r), "g": .number(color.g), "b": .number(color.b)])
    }

    /// Action rapide : allume aussi, pour qu'elle se voie sur un appareil éteint.
    func quick(_ command: JSONValue, on ids: Set<UUID>) {
        send(["type": "power", "on": true], to: ids)
        send(command, to: ids)
    }

    private func attempt(_ commands: [JSONValue], on id: UUID) {
        do { for command in commands { try devices.send(command, to: id) } }
        catch { problem = "\(devices.device(id)?.name ?? "Appareil") : \(error.localizedDescription)" }
    }

    // MARK: Effets logiciels

    func start(_ effect: SoftwareEffect, speed: Double = 50) { start(effect, speed: speed, on: ready) }

    private func start(_ effect: SoftwareEffect, speed: Double, on group: [SavedDevice]) {
        guard !group.isEmpty else { problem = "Aucun appareil connecté."; return }
        let ids = group.map(\.id)
        let color = running.flatMap { $0.devices.contains(where: ids.contains) ? $0.color : nil }
            ?? LightState(group[0].state).displayed ?? .white
        // D'un effet à l'autre, l'état d'origine reste celui d'avant le premier.
        let original = before
        leaveEffect(ids)
        // Un seul effet à la fois : les appareils de l'ancien retrouvent leur état.
        stopEffect()
        problem = nil
        before = Dictionary(uniqueKeysWithValues: group.map { ($0.id, original[$0.id] ?? LightState($0.state).commands) })
        running = Running(effect: effect, speed: speed, color: color, devices: ids)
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

    /// Retire ces appareils de l'effet en cours, qui continue sur les autres.
    func leaveEffect(_ ids: [UUID]) {
        guard let playing = running?.devices else { return }
        let rest = playing.filter { !ids.contains($0) }
        if rest.isEmpty { return stopEffect(restore: false) }
        if rest.count == playing.count { return }
        running?.devices = rest
        for id in ids { before[id] = nil }
    }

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
        let states = targets.map { ($0.id, before[$0.id] ?? LightState($0.state).commands) }
        scenes.append(LightScene(
            id: UUID(), name: name, symbol: "sparkles", devices: Dictionary(uniqueKeysWithValues: states),
            animation: current.map { .init(id: $0.effect.id, speed: $0.speed) }
        ))
        storeScenes()
    }

    func deleteScene(_ id: UUID) {
        scenes.removeAll { $0.id == id }
        storeScenes()
    }

    /// Ce que la scène demande à chacun des appareils donnés.
    static func orders(for scene: LightScene, among devices: [SavedDevice]) -> [(device: SavedDevice, commands: [JSONValue])] {
        let concerned = scene.devices.isEmpty ? devices : devices.filter { scene.devices[$0.id] != nil }
        return concerned.enumerated().map { ($1, scene.devices[$1.id] ?? scene.cycle[$0 % scene.cycle.count]) }
    }

    /// Sans `ids` : une scène enregistrée vise ses propres appareils, une scène fournie ceux de l'écran ouvert.
    func activate(_ scene: LightScene, on ids: Set<UUID>? = nil) {
        let orders = Self.orders(for: scene, among: connected(ids != nil ? members(ids) : scene.devices.isEmpty ? targets : devices.devices))
        let wanted = orders.map(\.device)
        guard !wanted.isEmpty else { problem = "Aucun appareil de cette scène n'est connecté."; return }
        problem = nil
        leaveEffect(wanted.map(\.id))
        for order in orders { attempt(order.commands, on: order.device.id) }
        guard let animation = scene.animation else { return }
        guard let effect = devices.engine.effects.first(where: { $0.id == animation.id }) else {
            problem = "Effet \(animation.id) absent du cœur actif."
            return
        }
        start(effect, speed: animation.speed, on: devices.devices.filter { device in wanted.contains { $0.id == device.id } })
    }
}
