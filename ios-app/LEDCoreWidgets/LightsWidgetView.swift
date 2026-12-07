import AppIntents
import SwiftUI
import WidgetKit

// Aplats seulement : ni ombre, ni lueur, ni dégradé.

struct LightsWidgetView: View {
    let entry: LightsEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let lights = entry.lights
        Group {
            if lights.lights.allSatisfy({ $0.members != nil }) {
                Notice(icon: "lightbulb.led", text: "Ajoutez un appareil dans LEDCore.")
            } else if family == .systemLarge {
                LargeView(entry: entry)
            } else if let light = lights.main(entry.light) {
                if family == .systemMedium { MediumView(entry: entry, light: light) } else { MainLight(lights: lights, light: light) }
            } else {
                Notice(icon: "questionmark.circle", text: "Éclairage supprimé. Modifiez le widget pour en choisir un autre.")
            }
        }
        .widgetURL((family == .systemLarge && entry.light == nil ? nil : lights.main(entry.light)).map { SharedLights.url($0.id) })
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

private struct Notice: View {
    let icon: String
    let text: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.title2)
            Text(text).font(.caption).multilineTextAlignment(.center).minimumScaleFactor(0.7)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Pastille en haut à gauche, nom et état en bas.
private struct MainLight: View {
    let lights: SharedLights
    let light: SharedLights.Light

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            LightToggle(lights: lights, light: light, style: BadgeStyle(light: light))
            Spacer(minLength: 4)
            Text(light.name).font(.headline).lineLimit(2).minimumScaleFactor(0.8)
            Text(lights.status(light)).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

private struct MediumView: View {
    let entry: LightsEntry
    let light: SharedLights.Light

    var body: some View {
        HStack(spacing: 12) {
            MainLight(lights: entry.lights, light: light)
            VStack(spacing: 8) {
                ForEach(entry.lights.tiles(entry.tiles, around: light, count: 2)) { tile in
                    LightToggle(lights: entry.lights, light: tile, style: TileStyle(light: tile, isCompact: true))
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

private struct LargeView: View {
    let entry: LightsEntry

    var body: some View {
        let chosen = entry.light.flatMap(entry.lights.light)
        let tiles = entry.lights.tiles(entry.tiles, around: chosen?.members == nil ? nil : chosen, count: 4)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(chosen?.name ?? "Éclairages").font(.title3.bold()).lineLimit(1)
                Spacer()
                if let chosen { Text(entry.lights.status(chosen)).font(.subheadline).foregroundStyle(.secondary) }
            }
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                ForEach([0, 2], id: \.self) { row in
                    GridRow {
                        ForEach(row..<row + 2, id: \.self) { index in
                            if tiles.indices.contains(index) {
                                LightToggle(lights: entry.lights, light: tiles[index], style: TileStyle(light: tiles[index], isCompact: false))
                            } else {
                                Color.clear
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: Interrupteurs

/// `Toggle` montre le nouvel état dès le toucher, pendant que l'app joint les LED.
private struct LightToggle<Style: ToggleStyle>: View {
    let lights: SharedLights
    let light: SharedLights.Light
    let style: Style

    var body: some View {
        let isOn = lights.isOn(light)
        Toggle(isOn: isOn, intent: SetLEDPowerIntent(on: !isOn, devices: lights.devices(light).map { LEDDeviceEntity(id: $0.id, name: $0.name) })) {
            Text(light.name)
        }
        .toggleStyle(style)
        .disabled(lights.devices(light).isEmpty)
    }
}

private struct BadgeStyle: ToggleStyle {
    let light: SharedLights.Light

    func makeBody(configuration: Configuration) -> some View {
        Badge(light: light, isOn: configuration.isOn, size: 48).contentShape(.circle).accessibilityElement().accessibilityLabel(light.name)
    }
}

private struct TileStyle: ToggleStyle {
    let light: SharedLights.Light
    let isCompact: Bool

    func makeBody(configuration: Configuration) -> some View {
        let layout = isCompact ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        layout {
            Badge(light: light, isOn: configuration.isOn, size: isCompact ? 34 : 40).accessibilityHidden(true)
            if !isCompact { Spacer(minLength: 0) }
            VStack(alignment: .leading, spacing: 1) {
                Text(light.name).font(.subheadline.weight(.semibold)).lineLimit(isCompact ? 1 : 2)
                Text(configuration.isOn ? "Allumé" : "Éteint").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .minimumScaleFactor(0.8)
        }
        .padding(isCompact ? 8 : 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(.fill.tertiary, in: .rect(cornerRadius: 16))
        .contentShape(.rect(cornerRadius: 16))
    }
}

private struct Badge: View {
    let light: SharedLights.Light
    let isOn: Bool
    let size: CGFloat
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        // Bleu système : groupe, effet de l'appareil, ou couleur pas encore connue.
        let color = light.color
        Image(systemName: light.icon)
            .font(.system(size: size * 0.42, weight: .medium))
            .foregroundStyle(!isOn ? AnyShapeStyle(.secondary) : mode == .fullColor ? AnyShapeStyle((color?.luminance ?? 0) > 0.18 ? Color.black : .white) : AnyShapeStyle(.primary))
            .frame(width: size, height: size)
            .background {
                // Écran d'accueil teinté : iOS ne garde que l'opacité, une pastille pleine cacherait son icône.
                if !isOn { Circle().fill(.fill.secondary) }
                else if mode == .fullColor { Circle().fill(color?.color ?? .blue) }
                else { Circle().fill(.primary.opacity(0.4)).widgetAccentable() }
            }
            // Une LED blanche resterait invisible sur un fond clair.
            .overlay { if isOn { Circle().strokeBorder(.primary.opacity(0.12)) } }
    }
}
