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
    func placeholder(in context: Context) -> LightsEntry { LightsEntry(lights: .sample) }

    func snapshot(for configuration: LightsWidgetIntent, in context: Context) async -> LightsEntry {
        let entry = entry(configuration)
        // Galerie de widgets, avant le premier appairage.
        return context.isPreview && entry.lights.lights.allSatisfy { $0.members != nil } ? LightsEntry(lights: .sample) : entry
    }

    /// Aucune échéance : l'app prévient quand un état change.
    func timeline(for configuration: LightsWidgetIntent, in context: Context) async -> Timeline<LightsEntry> {
        Timeline(entries: [entry(configuration)], policy: .never)
    }

    private func entry(_ configuration: LightsWidgetIntent) -> LightsEntry {
        LightsEntry(lights: .load(), light: configuration.light?.id, tiles: configuration.tiles?.map(\.id) ?? [])
    }
}
