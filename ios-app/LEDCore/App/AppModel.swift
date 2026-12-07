import Foundation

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
    let server: HotReloadClient
    let lighting: LightingController
    let home: HomeLayout
    let lab: LabModel
    let shortcuts: ShortcutRunner

    private convenience init() {
        guard let url = Bundle.main.url(forResource: "core", withExtension: "js"), let embedded = try? Data(contentsOf: url)
        else { fatalError("core.js absent de l'app : lancer npm run build dans local-core-server") }
        let store: BundleStore
        do {
            store = try BundleStore(directory: .applicationSupportDirectory.appending(path: "Core"), embedded: embedded)
        } catch {
            fatalError("Stockage de l'app inaccessible : \(error)")
        }
        #if targetEnvironment(simulator)
        let transport = SimulatedTransport()
        #else
        let transport = CoreBluetoothTransport()
        #endif
        self.init(transport: transport, store: store, pairing: .load())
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
        transport: any BLETransport, store: BundleStore, pairing: Pairing?, defaults: UserDefaults = .standard,
        shortcutTimeout: Duration = .seconds(5)
    ) {
        let bridge = BLEBridge(transport: transport, log: log)
        self.bridge = bridge
        engine = CoreEngine(store: store, host: .live(bridge: bridge, log: log, defaults: defaults))
        devices = DeviceController(engine: engine, bridge: bridge, log: log, defaults: defaults)
        server = HotReloadClient(engine: engine, log: log, pairing: pairing, defaults: defaults)
        lighting = LightingController(devices: devices, defaults: defaults)
        home = HomeLayout(devices: devices, defaults: defaults)
        lab = LabModel(devices: devices, lighting: lighting, log: log, defaults: defaults)
        shortcuts = ShortcutRunner(devices: devices, lighting: lighting, lab: lab, log: log, timeout: shortcutTimeout)
        if let problem = engine.lastProblem { log.add(.error, problem) }
    }
}

extension CoreHost {
    /// Le contexte actif ne tourne que sur le thread principal.
    static func live(bridge: BLEBridge, log: LogStore, defaults: UserDefaults = .standard) -> CoreHost {
        CoreHost(
            write: { id, json in
                MainActor.assumeIsolated {
                    guard let id = UUID(uuidString: id),
                          let write = try? JSONDecoder().decode(CoreWrite.self, from: Data(json.utf8))
                    else { return log.add(.error, "host.ble.write : arguments invalides") }
                    do { try bridge.enqueue([write], to: id) } catch { log.add(.error, device: id, error.localizedDescription) }
                }
            },
            log: { text in MainActor.assumeIsolated { log.add(.info, "JS : \(text)") } },
            read: { key in MainActor.assumeIsolated { defaults.string(forKey: "core.\(key)") } },
            store: { key, value in MainActor.assumeIsolated { defaults.set(value, forKey: "core.\(key)") } }
        )
    }
}
