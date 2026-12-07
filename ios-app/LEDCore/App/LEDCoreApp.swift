import SwiftUI

@main
struct LEDCoreApp: App {
    @Environment(\.scenePhase) private var phase
    /// Les tests unitaires s'exécutent dans l'app : elle ne doit alors pas toucher au Bluetooth.
    private let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    init() {
        // La montre peut réveiller l'app en arrière-plan, sans écran.
        if !isTesting { AppModel.shared.watch.start() }
    }

    var body: some Scene {
        WindowGroup {
            if isTesting { Text("Tests en cours") } else { RootView(model: .shared) }
        }
        .onChange(of: phase) { _, phase in
            guard !isTesting else { return }
            let model = AppModel.shared
            switch phase {
            case .active:
                model.shortcuts.isForeground = true
                model.bridge.start()
                model.devices.connectAll()
                model.startPublishing()
            case .background:
                model.shortcuts.isForeground = false
                // iOS suspend l'app : rien ne doit rester à moitié envoyé.
                model.lab.stop()
                model.lighting.stopEffect()
                model.bridge.setScanning(false)
                model.devices.save()
                model.stopPublishing()
                // Siri apprend les scènes et appareils ajoutés pendant cette session.
                LEDShortcuts.updateAppShortcutParameters()
            default: break
            }
        }
    }
}
