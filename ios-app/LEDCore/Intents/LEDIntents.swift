import AppIntents
import Foundation

// Noms de types et de paramètres enregistrés dans les raccourcis : ne pas les renommer.
// `alwaysAllowed` : utilisables iPhone verrouillé, comme un interrupteur.

struct SendRawBLEHexIntent: AppIntent {
    static let title: LocalizedStringResource = "Envoyer une trame BLE"
    static let description: IntentDescription? = "Envoie des octets hexadécimaux tels quels sur le canal d'écriture de l'appareil, checksum compris."
    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "Trame", inputOptions: String.IntentInputOptions(keyboardType: .asciiCapable, capitalizationType: .none, autocorrect: false))
    var hex: String
    @Parameter(title: "Appareil") var device: LEDDeviceEntity

    static var parameterSummary: some ParameterSummary { Summary("Envoyer \(\.$hex) à \(\.$device)") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let bytes = [UInt8](hex: hex), bytes.count <= 512 else {
            throw ShortcutFailure(message: "Trame invalide. Exemple : 7e 04 04 f0 00 01 ff 00 ef")
        }
        let runner = AppModel.current.shortcuts
        _ = try await runner.run(runner.targets([device.id]).map { ($0, [["type": "raw", "hex": .string(bytes.hex)]]) })
        return .result(dialog: "\(bytes.count) octets envoyés à \(device.name).")
    }
}

struct LEDShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SetLEDPowerIntent(on: true), phrases: ["Allume les LED avec \(.applicationName)", "Allume \(.applicationName)"],
            shortTitle: "Allumer", systemImageName: "lightbulb.led.fill"
        )
        AppShortcut(
            intent: SetLEDPowerIntent(on: false), phrases: ["Éteins les LED avec \(.applicationName)", "Éteins \(.applicationName)"],
            shortTitle: "Éteindre", systemImageName: "lightbulb.slash"
        )
        AppShortcut(
            intent: SetLEDColorIntent(), phrases: ["Mets \(.applicationName) en \(\.$color)", "Change la couleur de \(.applicationName)"],
            shortTitle: "Couleur", systemImageName: "paintpalette.fill"
        )
        AppShortcut(
            intent: SetLEDBrightnessIntent(), phrases: ["Règle la luminosité de \(.applicationName)"],
            shortTitle: "Luminosité", systemImageName: "sun.max.fill"
        )
        AppShortcut(
            intent: ActivateLEDSceneIntent(), phrases: ["Active \(\.$scene) avec \(.applicationName)", "Active une scène \(.applicationName)"],
            shortTitle: "Scène ou effet", systemImageName: "sparkles"
        )
    }
}
