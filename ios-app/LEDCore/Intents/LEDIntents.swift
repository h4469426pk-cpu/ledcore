import AppIntents
import Foundation

// Noms de types et de paramètres enregistrés dans les raccourcis : ne pas les renommer.
// `alwaysAllowed` : utilisables iPhone verrouillé, comme un interrupteur.

private nonisolated let switchOn: JSONValue = ["type": "power", "on": true]

/// Les appareils muets sont signalés sans faire échouer le raccourci si les autres ont obéi.
private nonisolated func summary(_ success: String, _ problems: [String]) -> IntentDialog {
    let text = problems.isEmpty ? success : "\(success) Sauf : \(problems.joined(separator: " ; "))"
    return IntentDialog("\(text)")
}

struct SetLEDPowerIntent: AppIntent {
    static let title: LocalizedStringResource = "Allumer ou éteindre les LED"
    static let description: IntentDescription? = "Sans appareil choisi, agit sur tous."
    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "Action", default: true, displayName: Bool.IntentDisplayName(true: "Allumer", false: "Éteindre"))
    var on: Bool
    @Parameter(title: "Appareils") var devices: [LEDDeviceEntity]?

    static var parameterSummary: some ParameterSummary { Summary("\(\.$on) \(\.$devices)") }

    init() {}
    init(on: Bool) { self.on = on }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let runner = AppModel.current.shortcuts
        let command: JSONValue = ["type": "power", "on": .bool(on)]
        let problems = try await runner.run(runner.targets(devices?.map(\.id)).map { ($0, [command]) })
        return .result(dialog: summary(on ? "LED allumées." : "LED éteintes.", problems))
    }
}

struct SetLEDColorIntent: AppIntent {
    static let title: LocalizedStringResource = "Changer la couleur des LED"
    static let description: IntentDescription? = "Couleur de la liste, ou code comme #FF8800 saisi dans la recherche. Allume les LED si besoin."
    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "Couleur") var color: LEDColorEntity
    @Parameter(title: "Appareils") var devices: [LEDDeviceEntity]?

    static var parameterSummary: some ParameterSummary { Summary("Mettre \(\.$devices) en \(\.$color)") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let runner = AppModel.current.shortcuts
        let problems = try await runner.run(runner.targets(devices?.map(\.id)).map { ($0, [switchOn, color.command]) })
        return .result(dialog: summary("LED : \(color.name).", problems))
    }
}

struct SetLEDBrightnessIntent: AppIntent {
    static let title: LocalizedStringResource = "Régler la luminosité des LED"
    static let description: IntentDescription? = "De 1 à 100 %. Allume les LED si besoin."
    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "Luminosité", inclusiveRange: (1, 100)) var brightness: Int
    @Parameter(title: "Appareils") var devices: [LEDDeviceEntity]?

    static var parameterSummary: some ParameterSummary { Summary("Régler \(\.$devices) à \(\.$brightness) %") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let runner = AppModel.current.shortcuts
        let command: JSONValue = ["type": "brightness", "value": .number(Double(brightness))]
        let problems = try await runner.run(runner.targets(devices?.map(\.id)).map { ($0, [switchOn, command]) })
        return .result(dialog: summary("Luminosité : \(brightness) %.", problems))
    }
}

struct ActivateLEDSceneIntent: AppIntent {
    static let title: LocalizedStringResource = "Activer une scène ou un effet LED"
    static let description: IntentDescription? = "Scènes de LEDCore et effets joués par les appareils. Pour un effet sans nom, cherchez son numéro."
    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "Scène ou effet") var scene: LEDSceneEntity
    @Parameter(title: "Vitesse de l'effet", inclusiveRange: (1, 100)) var speed: Int?
    @Parameter(title: "Appareils") var devices: [LEDDeviceEntity]?

    static var parameterSummary: some ParameterSummary {
        Summary("Activer \(\.$scene)") {
            \.$speed
            \.$devices
        }
    }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = AppModel.current, runner = model.shortcuts
        let targets = try runner.targets(devices?.map(\.id))
        let orders: [ShortcutRunner.Order]
        var animation: LightScene?
        switch scene.content {
        case .scene(let light):
            orders = LightingController.orders(for: light, among: targets)
            if light.animation != nil { animation = light }
        case .effect(let driverID, let command):
            var fields = command
            if let speed { fields = fields.setting("speed", .number(Double(speed))) }
            orders = targets.filter { $0.driverID == driverID }.map { ($0, [switchOn, fields]) }
        }
        if orders.isEmpty { throw ShortcutFailure(message: "« \(scene.name) » ne concerne aucun des appareils choisis.") }
        let problems = try await runner.run(orders)
        guard let animation else { return .result(dialog: summary("\(scene.name) activé.", problems)) }
        // L'animation est calculée par l'iPhone : iOS suspend l'app dès la fin du raccourci.
        guard runner.isForeground else {
            return .result(dialog: summary("\(scene.name) activé en couleur fixe : son animation demande LEDCore à l'écran.", problems))
        }
        model.lighting.activate(animation, on: Set(targets.map(\.id)))
        return .result(dialog: summary("\(scene.name) activé.", problems))
    }
}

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
