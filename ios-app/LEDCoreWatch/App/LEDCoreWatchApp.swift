import SwiftUI

@main
struct LEDCoreWatchApp: App {
    @Environment(\.scenePhase) private var phase
    /// Les tests unitaires s'exécutent dans l'app : elle ne doit alors toucher ni au Bluetooth ni à l'iPhone.
    private let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    init() {
        if !isTesting { AppModel.shared.start() }
    }

    var body: some Scene {
        WindowGroup {
            if isTesting { Text("Tests en cours") } else { WatchRootView(model: .shared) }
        }
        .onChange(of: phase) { _, phase in
            guard !isTesting else { return }
            switch phase {
            case .active: AppModel.shared.shortcuts.isForeground = true
            case .background: AppModel.shared.enterBackground()
            default: break
            }
        }
    }
}
