import AppIntents
import Foundation

// Compilé dans l'app et dans les widgets. Noms et identifiants enregistrés dans les raccourcis : ne pas les changer.

private nonisolated let switchOn: JSONValue = ["type": "power", "on": true]

/// Les appareils muets sont signalés sans faire échouer le raccourci si les autres ont obéi.
nonisolated func summary(_ success: String, _ problems: [String]) -> IntentDialog {
    let text = problems.isEmpty ? success : "\(success) Sauf : \(problems.joined(separator: " ; "))"
    return IntentDialog("\(text)")
}

#if WIDGETS
/// Jamais atteint : ces actions s'exécutent dans l'app. Un refus vaut mieux qu'un faux succès.
private nonisolated func refusal() throws -> IntentDialog { throw CancellationError() }
#endif

struct SetLEDPowerIntent: AppIntent {
    static let title: LocalizedStringResource = "Allumer ou éteindre les LED"
    static let description: IntentDescription? = "Sans appareil choisi, agit sur tous."
    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "Action", default: true, displayName: Bool.IntentDisplayName(true: "Allumer", false: "Éteindre"))
    var on: Bool
    @Parameter(title: "Appareils") var devices: [LEDDeviceEntity]?

    /// Le Bluetooth et les pilotes sont dans l'app : un bouton de widget la réveille au lieu d'agir dans l'extension.
    @available(iOS 27.0, *) static var allowedExecutionTargets: IntentExecutionTargets { .main }

    static var parameterSummary: some ParameterSummary { Summary("\(\.$on) \(\.$devices)") }

    init() {}
    init(on: Bool, devices: [LEDDeviceEntity]? = nil) {
        self.on = on
        self.devices = devices
    }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        #if WIDGETS
        return .result(dialog: try refusal())
        #else
        let runner = AppModel.current.shortcuts
        let command: JSONValue = ["type": "power", "on": .bool(on)]
        let problems = try await runner.run(runner.targets(devices?.map(\.id)).map { ($0, [command]) })
        return .result(dialog: summary(on ? "LED allumées." : "LED éteintes.", problems))
        #endif
    }
}

struct SetLEDColorIntent: AppIntent {
    static let title: LocalizedStringResource = "Changer la couleur des LED"
    static let description: IntentDescription? = "Couleur de la liste, ou code comme #FF8800 saisi dans la recherche. Allume les LED si besoin."
    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "Couleur") var color: LEDColorEntity
    @Parameter(title: "Appareils") var devices: [LEDDeviceEntity]?

    @available(iOS 27.0, *) static var allowedExecutionTargets: IntentExecutionTargets { .main }

    static var parameterSummary: some ParameterSummary { Summary("Mettre \(\.$devices) en \(\.$color)") }

    init() {}
    init(color: LEDColorEntity, devices: [LEDDeviceEntity]?) {
        self.color = color
        self.devices = devices
    }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        #if WIDGETS
        return .result(dialog: try refusal())
        #else
        let runner = AppModel.current.shortcuts
        let problems = try await runner.run(runner.targets(devices?.map(\.id)).map { ($0, [switchOn, color.command]) })
        return .result(dialog: summary("LED : \(color.name).", problems))
        #endif
    }
}

struct SetLEDBrightnessIntent: AppIntent {
    static let title: LocalizedStringResource = "Régler la luminosité des LED"
    static let description: IntentDescription? = "De 1 à 100 %. Allume les LED si besoin."
    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "Luminosité", inclusiveRange: (1, 100)) var brightness: Int
    @Parameter(title: "Appareils") var devices: [LEDDeviceEntity]?
    /// Boutons de la Live Activity, absent des raccourcis. iOS met environ une seconde à livrer un toucher : le suivant
    /// part avec la même valeur affichée. Le palier s'ajoute donc ici à la valeur visée, et remplace `brightness`.
    @Parameter(title: "Palier") var step: Int?

    @available(iOS 27.0, *) static var allowedExecutionTargets: IntentExecutionTargets { .main }

    static var parameterSummary: some ParameterSummary { Summary("Régler \(\.$devices) à \(\.$brightness) %") }

    init() {}
    init(brightness: Int, step: Int? = nil, devices: [LEDDeviceEntity]?) {
        self.brightness = brightness
        self.step = step
        self.devices = devices
    }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        #if WIDGETS
        return .result(dialog: try refusal())
        #else
        let runner = AppModel.current.shortcuts
        let targets = try runner.targets(devices?.map(\.id))
        let brightness = step.map { runner.brightness(targets).stepped($0) } ?? brightness
        let command: JSONValue = ["type": "brightness", "value": .number(Double(brightness))]
        let problems = try await runner.run(targets.map { ($0, [switchOn, command]) })
        return .result(dialog: summary("Luminosité : \(brightness) %.", problems))
        #endif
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

    @available(iOS 27.0, *) static var allowedExecutionTargets: IntentExecutionTargets { .main }

    static var parameterSummary: some ParameterSummary {
        Summary("Activer \(\.$scene)") {
            \.$speed
            \.$devices
        }
    }

    init() {}
    init(scene: LEDSceneEntity, devices: [LEDDeviceEntity]?) {
        self.scene = scene
        self.devices = devices
    }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        #if WIDGETS
        return .result(dialog: try refusal())
        #else
        let runner = AppModel.current.shortcuts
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
        guard await runner.play(animation, on: targets) else {
            return .result(dialog: summary("\(scene.name) activé en couleur fixe : son animation demande LEDCore à l'écran.", problems))
        }
        return .result(dialog: summary("\(scene.name) activé.", problems))
        #endif
    }
}

nonisolated extension Int {
    /// Luminosité au palier suivant, sans jamais éteindre.
    func stepped(_ step: Int) -> Int { step < 0 ? Swift.max(1, self + step) : self < step ? step : Swift.min(100, self + step) }
}

#if os(iOS)
// Avant iOS 27, seul ce protocole fait exécuter dans l'app l'action d'un widget. Il permet aussi d'y démarrer une Live Activity.
extension SetLEDPowerIntent: LiveActivityIntent {}
extension SetLEDColorIntent: LiveActivityIntent {}
extension SetLEDBrightnessIntent: LiveActivityIntent {}
extension ActivateLEDSceneIntent: LiveActivityIntent {}
#endif
