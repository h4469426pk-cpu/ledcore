import SwiftUI

@main
struct LEDCoreApp: App {
    @Environment(\.scenePhase) private var phase
    /// Les tests unitaires s'exécutent dans l'app : elle ne doit alors toucher ni au Bluetooth ni au réseau.
    private let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    var body: some Scene {
        WindowGroup {
            if isTesting { Text("Tests en cours") } else { HomeView(model: .shared) }
        }
        .onChange(of: phase) { _, phase in
            guard !isTesting else { return }
            let model = AppModel.shared
            switch phase {
            case .active:
                model.bridge.start()
                model.devices.connectAll()
                model.server.start()
            case .background:
                model.bridge.setScanning(false)
                model.devices.save()
                model.server.stop()
            default: break
            }
        }
    }
}
