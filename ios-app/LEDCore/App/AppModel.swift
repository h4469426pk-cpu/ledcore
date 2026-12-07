import Foundation

/// Assemble les services une seule fois pour toute l'app.
final class AppModel {
    static let shared = AppModel()

    let log = LogStore()
    let engine: CoreEngine
    let bridge: BLEBridge
    let devices: DeviceController
    let server: HotReloadClient

    private init() {
        guard let url = Bundle.main.url(forResource: "core", withExtension: "js"), let embedded = try? Data(contentsOf: url)
        else { fatalError("core.js absent de l'app : lancer npm run build dans local-core-server") }
        let store: BundleStore
        do {
            store = try BundleStore(directory: .applicationSupportDirectory.appending(path: "Core"), embedded: embedded)
        } catch {
            fatalError("Stockage de l'app inaccessible : \(error)")
        }
        let bridge = BLEBridge(transport: CoreBluetoothTransport(), log: log)
        self.bridge = bridge
        engine = CoreEngine(store: store, host: .live(bridge: bridge, log: log))
        devices = DeviceController(engine: engine, bridge: bridge, log: log)
        server = HotReloadClient(engine: engine, log: log, pairing: .load())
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
