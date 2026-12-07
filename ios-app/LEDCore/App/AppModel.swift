import Foundation
import WidgetKit

/// Assemble les services une seule fois pour toute l'app.
final class AppModel {
    static let shared = AppModel()
    /// Modèle des raccourcis : celui de l'app, sauf dans les tests qui en fournissent un autre.
    @TaskLocal static var override: AppModel?
    static var current: AppModel { override ?? shared }

    let log = LogStore()
    let engine: CoreEngine
    let bridge: BLEBridge
    let devices: DeviceController
    let lighting: LightingController
    let home: HomeLayout
    let lab: LabModel
    let shortcuts: ShortcutRunner
    let activity: LiveActivityManager
    let watch: WatchLink
    /// Stockage commun avec les widgets.
    private let shared: UserDefaults?
    private var publishing: Task<Void, Never>?

    private convenience init() {
        guard let core = Bundle.main.url(forResource: "core", withExtension: "js"), let core = try? Data(contentsOf: core),
              let builtins = Bundle.main.url(forResource: "drivers", withExtension: "json"), let builtins = try? Data(contentsOf: builtins)
        else { fatalError("core.js ou drivers.json absent de l'app : lancer npm run build dans led-drivers") }
        Self.removeServerLeftovers()
        let store: DriverStore
        do {
            store = try DriverStore(directory: .applicationSupportDirectory.appending(path: "LEDCore/drivers"), core: core, builtins: builtins)
        } catch {
            fatalError("Stockage de l'app inaccessible : \(error)")
        }
        #if targetEnvironment(simulator)
        let transport = SimulatedTransport()
        #else
        let transport = CoreBluetoothTransport()
        #endif
        self.init(transport: transport, store: store, shared: SharedLights.defaults, activities: SystemActivityHost(), watch: SystemWatchChannel())
        #if targetEnvironment(simulator)
        // `-demo YES` au lancement : les appareils fictifs sont déjà enregistrés.
        if UserDefaults.standard.bool(forKey: "demo"), devices.devices.isEmpty {
            for (discovery, name) in zip(SimulatedTransport.devices, ["Barre bureau", "Ruban écran", "Ruban étagère"]) {
                if let match = engine.match(discovery) { devices.add(discovery, driverID: match.driverId) }
                devices.rename(discovery.id, to: name)
            }
        }
        #endif
    }

    init(
        transport: any BLETransport, store: DriverStore, defaults: UserDefaults = .standard, shared: UserDefaults? = nil,
        activities: (any LiveActivityHost)? = nil, watch channel: (any WatchChannel)? = nil, shortcutTimeout: Duration = .seconds(5)
    ) {
        self.shared = shared
        let bridge = BLEBridge(transport: transport, log: log)
        self.bridge = bridge
        engine = CoreEngine(store: store, log: { [log] text in MainActor.assumeIsolated { log.add(.info, "JS : \(text)") } })
        devices = DeviceController(engine: engine, bridge: bridge, log: log, defaults: defaults)
        lighting = LightingController(devices: devices, defaults: defaults)
        home = HomeLayout(devices: devices, defaults: defaults)
        lab = LabModel(devices: devices, lighting: lighting, log: log, defaults: defaults)
        shortcuts = ShortcutRunner(devices: devices, lighting: lighting, log: log, timeout: shortcutTimeout)
        activity = LiveActivityManager(defaults: shared, host: activities)
        watch = WatchLink(channel: channel, devices: devices, home: home, lighting: lighting, shortcuts: shortcuts, defaults: defaults)
        activity.content = { [weak self] in self.map { ($0.activityState, $0.devices.devices.contains { LightState($0.state).isOn }) } }
        shortcuts.refusal = { [lab] id in lab.phase != .idle && lab.target == id ? "fuzzer en cours" : nil }
        shortcuts.onStart = { [weak self] in self?.activity.changed() }
        shortcuts.onFinish = { [weak self] in
            self?.publish()
            await self?.activity.flush()
        }
        // App en arrière-plan, réveillée par un ruban qui annonce un changement. À l'écran, `startPublishing` s'en charge.
        devices.onSave = { [weak self] in if self?.publishing == nil { self?.publish() } }
        for (id, problem) in engine.problems { log.add(.error, "\(id) : \(problem)") }
    }

    // MARK: Widgets et Live Activity

    var lights: SharedLights {
        let running = lighting.running
        return SharedLights(lights: home.tiles.map { tile in
            if let group = home.group(tile.id) {
                return .init(id: group.id, name: group.name, icon: group.icon, members: home.members(.group(group.id)).map(\.id))
            }
            let device = devices.device(tile.id), state = LightState(device?.state)
            // Un effet logiciel change de couleur dix fois par seconde : le widget montre celle de départ.
            let color = running?.devices.contains(tile.id) == true ? running?.color : state.displayed
            return .init(
                id: tile.id, name: device?.name ?? "Appareil", icon: device.map(devices.icon) ?? "lightbulb.led.fill",
                isOn: state.isOn, color: state.isOn ? color : nil
            )
        })
    }

    /// Ne réveille les widgets que si quelque chose a changé.
    func publish() {
        activity.changed()
        watch.publish()
        let lights = lights
        guard let shared, SharedLights.load(shared) != lights else { return }
        lights.save(shared)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// App à l'écran : suit les changements, une fois par seconde au plus (curseurs).
    func startPublishing() {
        guard publishing == nil else { return }
        publishing = Task { [weak self] in
            while !Task.isCancelled {
                self?.publish()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
    func stopPublishing() {
        publishing?.cancel()
        publishing = nil
        publish()
    }

    /// Versions 0.2 et antérieures : cœurs téléchargés depuis le Mac, son adresse et le code d'appairage.
    private static func removeServerLeftovers() {
        try? FileManager.default.removeItem(at: .applicationSupportDirectory.appending(path: "Core"))
        UserDefaults.standard.removeObject(forKey: "serverAddress")
        SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: "ledcore", kSecAttrAccount: "pairing-code"] as CFDictionary)
    }
}
