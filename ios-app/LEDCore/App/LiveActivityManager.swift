import ActivityKit
import Foundation
import Observation

/// Ce que le gestionnaire demande à iOS. Remplacé dans les tests.
protocol LiveActivityHost {
    /// Réglages > LEDCore > Activités en direct.
    var isAllowed: Bool { get }
    func status(_ id: String) -> LiveActivityManager.Status
    func start(_ state: LEDControlAttributes.ContentState) throws -> String
    func update(_ id: String, _ state: LEDControlAttributes.ContentState) async
    /// nil : disparaît tout de suite.
    func end(_ id: String, _ state: LEDControlAttributes.ContentState, until date: Date?) async
    /// Retire les activités terminées encore affichées.
    func clear(except id: String?) async
}

/// Décide quand la Live Activity paraît, change et disparaît. Une seule à la fois.
@Observable
final class LiveActivityManager {
    enum Status { case active, ended, gone }
    /// Survit à la fermeture de l'app, comme l'activité elle-même.
    private nonisolated struct Memory: Codable, Equatable {
        var id: String?
        var started = Date.distantPast
        /// Démarrée à la main, LED éteintes : reste jusqu'au prochain cycle allumé puis éteint.
        var isHeld = false
        /// Balayée : ne revient pas avant que toutes les LED aient été éteintes.
        var isDismissed = false
    }
    /// Durée après laquelle iOS arrête lui-même une activité.
    static let lifetime = 8 * 3600.0

    var settings: LiveActivitySettings {
        didSet {
            guard settings != oldValue else { return }
            write(settings, "liveActivity")
            if settings.isEnabled, !oldValue.isEnabled { restart() } else { sync() }
        }
    }
    private(set) var isRunning = false
    private(set) var problem: String?

    /// Contenu à montrer, et vrai état des LED.
    @ObservationIgnored var content: () -> (state: LEDControlAttributes.ContentState, isOn: Bool)? = { nil }
    @ObservationIgnored private let host: (any LiveActivityHost)?
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var memory: Memory { didSet { if memory != oldValue { write(memory, "liveActivity.memory") } } }
    @ObservationIgnored private var sent: LEDControlAttributes.ContentState?
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var isDue = false

    init(defaults: UserDefaults?, host: (any LiveActivityHost)?, now: @escaping () -> Date = { .now }) {
        func read<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
            defaults?.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
        }
        self.defaults = defaults
        self.host = host
        self.now = now
        settings = read(LiveActivitySettings.self, "liveActivity") ?? .init()
        memory = read(Memory.self, "liveActivity.memory") ?? .init()
        isRunning = memory.id != nil
    }

    private func write(_ value: some Encodable, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults?.set(data, forKey: key) }
    }

    var isAllowed: Bool { host?.isAllowed ?? false }

    /// Démarrage à la main, même LED éteintes ou après un balayage.
    func restart() {
        memory.isHeld = true
        memory.isDismissed = false
        sync()
    }

    /// Un état a pu changer.
    func changed() { if settings.isEnabled || memory.id != nil { sync() } }

    /// À attendre avant la fin d'un raccourci : iOS suspend ensuite l'app.
    func flush() async {
        changed()
        await worker?.value
    }

    /// Une étape à la fois : les mises à jour arrivent dans l'ordre, et seule la dernière compte.
    private func sync() {
        guard host != nil else { return }
        isDue = true
        guard worker == nil else { return }
        worker = Task {
            while isDue {
                isDue = false
                await step()
            }
            worker = nil
        }
    }

    private func step() async {
        guard let host, let (state, isOn) = content() else { return }
        if let id = memory.id { check(host.status(id), host) }
        let wanted = isWanted(isOn) && state.main != nil
        if let id = memory.id {
            if !wanted {
                memory.id = nil
                let delay = settings.isEnabled && state.main != nil ? settings.closeDelay : 0
                await host.end(id, state, until: delay > 0 ? now().addingTimeInterval(Double(delay) * 60) : nil)
            } else if sent != state {
                sent = state
                await host.update(id, state)
            }
        } else if wanted, host.isAllowed {
            do {
                let id = try host.start(state)
                memory.id = id
                memory.started = now()
                sent = state
                problem = nil
                await host.clear(except: id)
            } catch { problem = error.localizedDescription }
        }
        if !settings.isEnabled { await host.clear(except: nil) }
        if isRunning != (memory.id != nil) { isRunning = memory.id != nil }
    }

    private func check(_ status: Status, _ host: any LiveActivityHost) {
        guard status != .active else { return }
        memory.id = nil
        // Disparue avant la limite d'iOS, sans que l'app l'ait fermée : balayée par l'utilisateur.
        if status == .gone, host.isAllowed, now().timeIntervalSince(memory.started) < Self.lifetime {
            memory.isDismissed = true
            memory.isHeld = false
        }
    }

    private func isWanted(_ isOn: Bool) -> Bool {
        guard settings.isEnabled else { return false }
        if isOn { memory.isHeld = false }
        guard settings.isAutomatic else { return !memory.isDismissed }
        if !isOn, !memory.isHeld { memory.isDismissed = false }
        return !memory.isDismissed && (isOn || memory.isHeld)
    }
}

struct SystemActivityHost: LiveActivityHost {
    private typealias LEDActivity = Activity<LEDControlAttributes>

    var isAllowed: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    func status(_ id: String) -> LiveActivityManager.Status {
        switch LEDActivity.activities.first(where: { $0.id == id })?.activityState {
        case .active, .stale, .pending: .active
        case .ended: .ended
        default: .gone
        }
    }
    func start(_ state: LEDControlAttributes.ContentState) throws -> String {
        try LEDActivity.request(attributes: .init(), content: .init(state: state, staleDate: nil)).id
    }
    func update(_ id: String, _ state: LEDControlAttributes.ContentState) async {
        for activity in LEDActivity.activities where activity.id == id { await activity.update(.init(state: state, staleDate: nil)) }
    }
    func end(_ id: String, _ state: LEDControlAttributes.ContentState, until date: Date?) async {
        for activity in LEDActivity.activities where activity.id == id {
            await activity.end(.init(state: state, staleDate: nil), dismissalPolicy: date.map { .after($0) } ?? .immediate)
        }
    }
    func clear(except id: String?) async {
        for activity in LEDActivity.activities where activity.id != id { await activity.end(nil, dismissalPolicy: .immediate) }
    }
}

// MARK: Contenu

extension AppModel {
    /// `expected` : état visé par les raccourcis en cours, montré sans attendre la réponse des LED.
    var activityState: ActivityState {
        let settings = activity.settings, tiles = home.tiles.map(\.id)
        let all = devices.devices.map { device in
            var device = device
            device.state = shortcuts.expected[device.id] ?? device.state
            return device
        }
        guard !all.isEmpty else { return ActivityState() }
        let main = settings.main.flatMap { tiles.contains($0) ? $0 : nil } ?? tiles[0]
        let slots = (settings.slots ?? tiles).filter { $0 != main && tiles.contains($0) }.prefix(LiveActivitySettings.slotCount)
        var state = ActivityState()
        func item(_ id: UUID) -> ActivityState.Item {
            let members = home.members(home.target(id)).map(\.id), group = home.group(id)
            for member in members where !state.devices.contains(member) { state.devices.append(member) }
            let concerned = all.filter { members.contains($0.id) }, lit = concerned.filter { LightState($0.state).isOn }
            let detail = lit.isEmpty ? "Éteint" : lookName(lit)
                ?? (lit.count < concerned.count ? "\(lit.count) sur \(concerned.count) allumé\(lit.count > 1 ? "s" : "")" : "Allumé")
            return .init(
                id: id, name: Self.short(group?.name ?? concerned.first?.name ?? "Appareil"),
                icon: group?.icon ?? concerned.first.map(devices.icon) ?? "lightbulb.led.fill", isOn: !lit.isEmpty,
                color: lit.lazy.compactMap { device in
                    // Un effet logiciel change dix fois par seconde : couleur de départ.
                    self.lighting.running.flatMap { $0.devices.contains(device.id) ? $0.color : nil } ?? LightState(device.state).displayed
                }.first,
                brightness: shortcuts.brightness(concerned), detail: Self.short(detail), members: members.compactMap { state.devices.firstIndex(of: $0) }
            )
        }
        state.main = item(main)
        state.slots = slots.map(item)
        state.swatches = (settings.swatches ?? defaultSwatches).compactMap(swatch)
        state.look = settings.look(theme: ThemeManager(), lights: state.main?.color)
        return state
    }

    /// Un nom très long ferait dépasser les 4 Ko.
    private static func short(_ text: String) -> String {
        var text = String(text.prefix(40))
        while text.utf8.count > 80 { text.removeLast() }
        return text
    }

    /// Effet, ou scène dont tous les réglages sont encore en place.
    private func lookName(_ lit: [SavedDevice]) -> String? {
        if let running = lighting.running, lit.contains(where: { running.devices.contains($0.id) }) { return running.effect.name }
        let scene = (lighting.scenes + LightScene.presets).first { scene in
            let orders = LightingController.orders(for: scene, among: lit)
            return orders.count == lit.count && orders.allSatisfy { LightState($0.device.state).commands == $0.commands }
        }
        if let scene { return scene.name }
        return lit.lazy.compactMap { device in
            switch LightState(device.state).look {
            case .effect(let id, _): self.devices.driver(device.driverID).map { LEDSceneEntity($0, effect: id).name }
            case .candle: "Bougie"
            default: nil
            }
        }.first
    }

    var defaultSwatches: [String] {
        let favorites = lighting.favorites.map { String($0.hex.dropFirst()) }
        return Array((favorites + ["white-2000", "white-7000", "FF0000", "0000FF"].filter { !favorites.contains($0) }).prefix(LiveActivitySettings.slotCount))
    }

    /// nil : scène supprimée depuis.
    func swatch(_ id: String) -> ActivityState.Swatch? {
        if let color = LEDColorEntity(code: id) { return .init(id: color.id, name: color.name, color: color.preview) }
        guard let scene = (lighting.scenes + LightScene.presets).first(where: { "scene:\($0.id.uuidString)" == id }) else { return nil }
        let commands = scene.cycle.first ?? scene.devices.min { $0.key.uuidString < $1.key.uuidString }?.value ?? []
        let color = commands.lazy.compactMap { command -> RGBColor? in
            if let kelvin = command["kelvin"]?.number { return .white(kelvin: kelvin) }
            guard let r = command["r"]?.number, let g = command["g"]?.number, let b = command["b"]?.number else { return nil }
            return RGBColor(r: r, g: g, b: b)
        }.first
        return .init(id: id, name: Self.short(scene.name), color: color ?? .white, symbol: scene.symbol)
    }
}

extension LiveActivitySettings {
    /// Le thème est envoyé en couleurs : l'extension n'a pas accès aux réglages de l'app.
    func look(theme: ThemeManager, lights: RGBColor?) -> LEDControlAttributes.ContentState.Look {
        let accent = (theme.chameleon ? lights : nil) ?? theme.palette.colors.0
        var look = LEDControlAttributes.ContentState.Look(style: style, density: density, island: island)
        look.keyline = switch tint {
        case .neutral: nil
        case .lights: lights
        case .theme: accent
        }
        guard style == .theme else { return look }
        look.accent = accent
        look.isDark = theme.appearance.scheme.map { $0 == .dark }
        look.background = switch theme.appearance {
        case .system: nil
        case .crystal: RGBColor(r: 247, g: 247, b: 247)
        case .smoke: RGBColor(r: 26, g: 26, b: 26)
        case .oled: .black
        }
        return look
    }
}
