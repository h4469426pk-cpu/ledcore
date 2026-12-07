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
    let lighting: LightingController
    let home: HomeLayout
    let lab: LabModel
    let shortcuts: ShortcutRunner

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
        self.init(transport: transport, store: store)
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
        transport: any BLETransport, store: DriverStore, defaults: UserDefaults = .standard,
        shortcutTimeout: Duration = .seconds(5)
    ) {
        let bridge = BLEBridge(transport: transport, log: log)
        self.bridge = bridge
        engine = CoreEngine(store: store, log: { [log] text in MainActor.assumeIsolated { log.add(.info, "JS : \(text)") } })
        devices = DeviceController(engine: engine, bridge: bridge, log: log, defaults: defaults)
        lighting = LightingController(devices: devices, defaults: defaults)
        home = HomeLayout(devices: devices, defaults: defaults)
        lab = LabModel(devices: devices, lighting: lighting, log: log, defaults: defaults)
        shortcuts = ShortcutRunner(devices: devices, lighting: lighting, lab: lab, log: log, timeout: shortcutTimeout)
        for (id, problem) in engine.problems { log.add(.error, "\(id) : \(problem)") }
    }

    /// Versions 0.2 et antérieures : cœurs téléchargés depuis le Mac, son adresse et le code d'appairage.
    private static func removeServerLeftovers() {
        try? FileManager.default.removeItem(at: .applicationSupportDirectory.appending(path: "Core"))
        UserDefaults.standard.removeObject(forKey: "serverAddress")
        SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: "ledcore", kSecAttrAccount: "pairing-code"] as CFDictionary)
    }
}
