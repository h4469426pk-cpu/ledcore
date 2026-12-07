import Foundation
import Observation

/// Assemble les services de la montre. Même nom que sur iPhone : les actions Siri sont communes.
@Observable
final class AppModel {
    static let shared = AppModel()
    /// Modèle des actions : celui de l'app, sauf dans les tests.
    @TaskLocal static var override: AppModel?
    static var current: AppModel { override ?? shared }

    @ObservationIgnored let log = LogStore()
    @ObservationIgnored let engine: CoreEngine
    @ObservationIgnored let bridge: BLEBridge
    @ObservationIgnored let devices: DeviceController
    @ObservationIgnored let lighting: LightingController
    @ObservationIgnored let home: HomeLayout
    @ObservationIgnored let shortcuts: WatchRouter
    @ObservationIgnored let transport: MappedTransport
    /// L'iPhone a envoyé sa configuration au moins une fois.
    private(set) var isConfigured: Bool

    @ObservationIgnored private let phone: any PhoneChannel
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var applying: Task<Void, Never>?
    private static let dateKey = "watch.config"

    private convenience init() {
        guard let core = Bundle.main.url(forResource: "core", withExtension: "js"), let core = try? Data(contentsOf: core),
              let builtins = Bundle.main.url(forResource: "drivers", withExtension: "json"), let builtins = try? Data(contentsOf: builtins)
        else { fatalError("core.js ou drivers.json absent de l'app : lancer npm run build dans led-drivers") }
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
        self.init(transport: transport, store: store, phone: SystemPhoneChannel())
    }

    init(
        transport: any BLETransport, store: DriverStore, phone: any PhoneChannel, defaults: UserDefaults = .standard,
        shortcutTimeout: Duration = .seconds(5), patience: Duration = .seconds(WatchRequest.lifetime)
    ) {
        self.phone = phone
        self.defaults = defaults
        isConfigured = defaults.object(forKey: Self.dateKey) != nil
        let mapped = MappedTransport(transport, defaults: defaults)
        self.transport = mapped
        bridge = BLEBridge(transport: mapped, log: log)
        engine = CoreEngine(store: store, log: { [log] text in MainActor.assumeIsolated { log.add(.info, "JS : \(text)") } })
        devices = DeviceController(engine: engine, bridge: bridge, log: log, defaults: defaults)
        lighting = LightingController(devices: devices, defaults: defaults)
        home = HomeLayout(devices: devices, defaults: defaults)
        let local = ShortcutRunner(devices: devices, lighting: lighting, log: log, timeout: shortcutTimeout)
        shortcuts = WatchRouter(phone: phone, transport: mapped, devices: devices, local: local, defaults: defaults, patience: patience)
        phone.onConfig = { [weak self] in self?.receive($0) }
    }

    func start() { Task { await phone.start() } }

    func enterBackground() {
        lighting.stopEffect()
        bridge.setScanning(false)
        shortcuts.isForeground = false
        shortcuts.releaseLinks()
        devices.save()
        shortcuts.report()
    }

    // MARK: Configuration reçue de l'iPhone

    private func receive(_ data: Data) {
        guard let config = try? JSONDecoder().decode(WatchConfig.self, from: data) else {
            log.add(.error, "Configuration de l'iPhone illisible")
            return
        }
        // Dans l'ordre d'arrivée : l'essai d'un pilote prend du temps.
        applying = Task { [previous = applying] in
            await previous?.value
            await apply(config)
        }
    }

    private func apply(_ config: WatchConfig) async {
        guard config.date > defaults.double(forKey: Self.dateKey) else { return }
        await apply(config.drivers)
        let kept = shortcuts.unconfirmed(since: config.acknowledged)
        devices.replace(config.devices.map { device in
            // Connecté ici, ou piloté sans l'iPhone : l'état de la montre est le plus récent.
            guard kept.contains(device.id) || bridge.links[device.id] == .ready, let known = devices.device(device.id) else { return device }
            var device = device
            device.state = known.state
            return device
        })
        for id in transport.pairs.keys where devices.device(id) == nil { transport.pair(id, with: nil) }
        home.replace(groups: config.groups, tiles: config.tiles)
        lighting.replace(scenes: config.scenes, favorites: config.favorites)
        for key in WatchConfig.themeKeys where defaults.string(forKey: key) != config.theme[key] { defaults.set(config.theme[key], forKey: key) }
        defaults.set(config.date, forKey: Self.dateKey)
        isConfigured = true
    }

    private func apply(_ drivers: [DriverFile]) async {
        for old in engine.library where !drivers.contains(where: { $0.id == old.id }) {
            do {
                if !engine.isBuiltin(old.id) { try engine.delete(old.id) } else if engine.isModified(old) { try engine.resetBuiltins([old.id]) }
            } catch { log.add(.error, "\(old.id) : \(error.localizedDescription)") }
        }
        for driver in drivers where !engine.library.contains(driver) {
            do { try await engine.save(driver) } catch { log.add(.error, "\(driver.id) : \(error.localizedDescription)") }
        }
    }
}
