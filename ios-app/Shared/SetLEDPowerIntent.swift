import AppIntents
import Foundation

// Compilé dans l'app et dans les widgets. Noms et identifiants enregistrés dans les raccourcis : ne pas les changer.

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
        // Jamais atteint : voir `allowedExecutionTargets`. Un refus vaut mieux qu'un faux succès.
        let dialog: IntentDialog? = nil
        guard let dialog else { throw CancellationError() }
        return .result(dialog: dialog)
        #else
        let runner = AppModel.current.shortcuts
        let command: JSONValue = ["type": "power", "on": .bool(on)]
        let problems = try await runner.run(runner.targets(devices?.map(\.id)).map { ($0, [command]) })
        return .result(dialog: summary(on ? "LED allumées." : "LED éteintes.", problems))
        #endif
    }
}

/// Avant iOS 27, seul ce protocole fait exécuter dans l'app l'action d'un widget.
extension SetLEDPowerIntent: LiveActivityIntent {}

struct LEDDeviceEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Appareil LED"
    static let defaultQuery = LEDDeviceQuery()

    /// Identifiant Bluetooth attribué par cet iPhone.
    var id: UUID
    @Property(title: "Nom") var name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)", image: .init(systemName: "lightbulb.led.fill")) }

    init(id: UUID, name: String) {
        self.id = id
        self.name = name
    }
}

struct LEDDeviceQuery: EntityStringQuery {
    @MainActor private var all: [LEDDeviceEntity] {
        #if WIDGETS
        SharedLights.load().lights.filter { $0.members == nil }.map { LEDDeviceEntity(id: $0.id, name: $0.name) }
        #else
        AppModel.current.devices.devices.map(LEDDeviceEntity.init)
        #endif
    }
    @MainActor func suggestedEntities() async throws -> [LEDDeviceEntity] { all }
    @MainActor func entities(for identifiers: [UUID]) async throws -> [LEDDeviceEntity] { all.filter { identifiers.contains($0.id) } }
    @MainActor func entities(matching string: String) async throws -> [LEDDeviceEntity] { all.filter { $0.name.localizedStandardContains(string) } }
}
