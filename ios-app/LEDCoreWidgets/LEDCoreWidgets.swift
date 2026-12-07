import AppIntents
import SwiftUI
import WidgetKit

@main
struct LEDCoreWidgets: WidgetBundle {
    var body: some Widget {
        LightsWidget()
        LEDActivityWidget()
    }
}

struct LightsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "lights", intent: LightsWidgetIntent.self, provider: LightsProvider()) { LightsWidgetView(entry: $0) }
            .configurationDisplayName("Éclairages")
            .description("Allumez et éteignez vos LED depuis l'écran d'accueil.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: Réglages du widget. Identifiants et noms de paramètres enregistrés par iOS : ne pas les changer.

/// Appareil ou groupe.
struct LEDLightEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Appareil ou groupe"
    static let defaultQuery = LEDLightQuery()

    var id: UUID
    var name: String
    var detail: String
    var icon: String
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(detail)", image: .init(systemName: icon))
    }
}

struct LEDLightQuery: EntityQuery {
    func suggestedEntities() async throws -> [LEDLightEntity] {
        SharedLights.load().lights.map { LEDLightEntity(id: $0.id, name: $0.name, detail: $0.members == nil ? "Appareil" : "Groupe", icon: $0.icon) }
    }
    /// Un éclairage supprimé garde sa place : sans lui, le widget passerait à un autre sans prévenir.
    func entities(for identifiers: [UUID]) async throws -> [LEDLightEntity] {
        let known = try await suggestedEntities()
        return identifiers.map { id in known.first { $0.id == id } ?? LEDLightEntity(id: id, name: "Supprimé", detail: "À remplacer", icon: "questionmark") }
    }
}

struct LightsWidgetIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Éclairages"
    static let description: IntentDescription? = "Choisit les appareils et groupes du widget."

    @Parameter(title: "Appareil ou groupe") var light: LEDLightEntity?
    @Parameter(title: "Boutons", size: [.systemMedium: 2, .systemLarge: 4]) var tiles: [LEDLightEntity]?

    static var parameterSummary: some ParameterSummary {
        When(widgetFamily: .equalTo, .systemSmall) {
            Summary { \.$light }
        } otherwise: {
            Summary {
                \.$light
                \.$tiles
            }
        }
    }
}

// MARK: Données

struct LightsEntry: TimelineEntry {
    var date = Date.now
    var lights: SharedLights
    var light: UUID?
    var tiles: [UUID] = []
}

struct LightsProvider: AppIntentTimelineProvider {
    private static let sample: SharedLights = {
        let bar = SharedLights.Light(id: UUID(), name: "Barre", icon: "light.strip.2.fill", isOn: true, color: RGBColor(r: 255, g: 150, b: 40))
        let desk = SharedLights.Light(id: UUID(), name: "Bureau", icon: "lamp.desk.fill", isOn: true, color: RGBColor(r: 60, g: 190, b: 255))
        let shelf = SharedLights.Light(id: UUID(), name: "Étagère", icon: "lightbulb.fill")
        return SharedLights(lights: [.init(id: UUID(), name: "Salon", icon: "lightbulb.2.fill", members: [bar.id, desk.id, shelf.id]), bar, desk, shelf])
    }()

    func placeholder(in context: Context) -> LightsEntry { LightsEntry(lights: Self.sample) }

    func snapshot(for configuration: LightsWidgetIntent, in context: Context) async -> LightsEntry {
        let entry = entry(configuration)
        // Galerie de widgets, avant le premier appairage.
        return context.isPreview && entry.lights.lights.allSatisfy { $0.members != nil } ? LightsEntry(lights: Self.sample) : entry
    }

    /// Aucune échéance : l'app prévient quand un état change.
    func timeline(for configuration: LightsWidgetIntent, in context: Context) async -> Timeline<LightsEntry> {
        Timeline(entries: [entry(configuration)], policy: .never)
    }

    private func entry(_ configuration: LightsWidgetIntent) -> LightsEntry {
        LightsEntry(lights: .load(), light: configuration.light?.id, tiles: configuration.tiles?.map(\.id) ?? [])
    }
}
