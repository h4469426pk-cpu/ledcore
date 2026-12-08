import AppIntents
import SwiftUI
import WidgetKit

@main
struct LEDCoreWatchWidgets: WidgetBundle {
    var body: some Widget { WatchLightWidget() }
}

struct WatchLightWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "watch-light", intent: WatchLightWidgetIntent.self, provider: WatchLightProvider()) { WatchLightView(entry: $0) }
            .configurationDisplayName("Éclairage")
            .description("Allume et éteint vos LED depuis la pile intelligente. Sur le cadran, ouvre leurs réglages.")
            .supportedFamilies([.accessoryRectangular, .accessoryCircular])
    }
}

/// Nom et paramètre enregistrés par watchOS : ne pas les changer.
struct WatchLightWidgetIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Éclairage"
    static let description: IntentDescription? = "Choisit l'appareil ou le groupe. Sans choix : toutes les LED."
    @Parameter(title: "Appareil ou groupe") var light: LEDLightEntity?
}

struct WatchLightEntry: TimelineEntry {
    var date = Date.now
    var lights: SharedLights
    var light: UUID?
}

struct WatchLightProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WatchLightEntry { WatchLightEntry(lights: .sample) }

    func snapshot(for configuration: WatchLightWidgetIntent, in context: Context) async -> WatchLightEntry {
        let entry = entry(configuration)
        return context.isPreview && entry.lights.lights.isEmpty ? WatchLightEntry(lights: .sample) : entry
    }

    /// Aucune échéance : l'app prévient quand un état change.
    func timeline(for configuration: WatchLightWidgetIntent, in context: Context) async -> Timeline<WatchLightEntry> {
        Timeline(entries: [entry(configuration)], policy: .never)
    }

    /// Une proposition par éclairage dans la galerie de la montre.
    func recommendations() -> [AppIntentRecommendation<WatchLightWidgetIntent>] {
        SharedLights.load().lights.map { light in
            let intent = WatchLightWidgetIntent()
            intent.light = LEDLightEntity(light)
            return AppIntentRecommendation(intent: intent, description: "\(light.name)")
        }
    }

    private func entry(_ configuration: WatchLightWidgetIntent) -> WatchLightEntry { WatchLightEntry(lights: .load(), light: configuration.light?.id) }
}

/// Aplats seulement : ni lueur, ni ombre, ni dégradé.
struct WatchLightView: View {
    let entry: WatchLightEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let light = entry.lights.main(entry.light)
        Group {
            if let light { content(light) } else { Label("Ouvrez LEDCore", systemImage: "lightbulb.led.fill").labelStyle(CompactLabel(isCompact: family == .accessoryCircular)) }
        }
        .widgetURL(light.map { SharedLights.url($0.id) })
        .containerBackground(.fill.tertiary, for: .widget)
    }

    @ViewBuilder private func content(_ light: SharedLights.Light) -> some View {
        let isOn = entry.lights.isOn(light), color = entry.lights.devices(light).first(where: \.isOn)?.color
        // Valeur absolue : deux touchers rapides ne s'annulent pas. Sur le cadran, watchOS ouvre l'app à la place.
        let intent = SetLEDPowerIntent(on: !isOn, devices: entry.lights.devices(light).map { LEDDeviceEntity(id: $0.id, name: $0.name) })
        if family == .accessoryCircular {
            Toggle(isOn: isOn, intent: intent) { Text(light.name) }.accessibilityLabel(light.name)
                .toggleStyle(BadgeToggle(icon: light.icon, color: color, size: nil))
        } else {
            HStack(spacing: 8) {
                Toggle(isOn: isOn, intent: intent) { Text(light.name) }.accessibilityLabel(light.name)
                    .toggleStyle(BadgeToggle(icon: light.icon, color: color, size: 42))
                VStack(alignment: .leading, spacing: 1) {
                    Text(light.name).font(.headline).lineLimit(2).minimumScaleFactor(0.8).widgetAccentable()
                    Text(entry.lights.status(light)).font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

private struct CompactLabel: LabelStyle {
    let isCompact: Bool
    func makeBody(configuration: Configuration) -> some View {
        if isCompact { configuration.icon } else { HStack { configuration.icon; configuration.title } }
    }
}

/// watchOS bascule l'affichage dès le toucher, avant la réponse des LED.
private struct BadgeToggle: ToggleStyle {
    let icon: String
    let color: RGBColor?
    /// nil : toute la place.
    let size: CGFloat?

    func makeBody(configuration: Configuration) -> some View {
        GeometryReader { space in
            LightBadge(icon: icon, color: color, isOn: configuration.isOn, size: min(space.size.width, space.size.height))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: size, height: size)
        .contentShape(.circle)
    }
}
