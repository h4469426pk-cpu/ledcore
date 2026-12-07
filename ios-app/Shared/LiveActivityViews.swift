import AppIntents
import SwiftUI
import WidgetKit

// Vues de la Live Activity, compilées aussi dans l'app pour l'aperçu des Réglages.

typealias ActivityState = LEDControlAttributes.ContentState

extension ActivityState {
    /// Les noms sont relus par l'app, qui retrouve les appareils par leur identifiant.
    func entities(_ item: Item) -> [LEDDeviceEntity] {
        item.members.filter(devices.indices.contains).map { LEDDeviceEntity(id: devices[$0], name: "") }
    }
}

extension ActivityState.Look {
    /// nil : fond d'iOS.
    var backgroundTint: Color? {
        switch style {
        case .flat: Color(.secondarySystemBackground)
        case .glass: .clear
        case .oled: .black
        case .theme: background?.color ?? Color(.systemBackground)
        }
    }
    var scheme: ColorScheme? { style == .oled ? .dark : isDark.map { $0 ? .dark : .light } }
}

// MARK: Écran verrouillé, 160 points de haut au plus

struct LockScreenView: View {
    let state: ActivityState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isLuminanceReduced) private var isDimmed

    var body: some View {
        Group {
            if let main = state.main {
                VStack(spacing: 8) {
                    HStack(spacing: 10) {
                        MasterToggle(state: state, item: main, size: 42)
                        ActivityTitle(item: main)
                        Spacer(minLength: 4)
                        if state.look.density != .compact { BrightnessButtons(state: state, item: main, showsValue: true) }
                    }
                    if !state.slots.isEmpty { SlotRow(state: state) }
                    if state.look.density == .full { SwatchRow(state: state, main: main) }
                }
            } else {
                Text("Ajoutez un appareil dans LEDCore.").font(.subheadline)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .environment(\.colorScheme, isDimmed ? .dark : state.look.scheme ?? scheme)
    }
}

// MARK: Morceaux communs

struct ActivityTitle: View {
    let item: ActivityState.Item

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(item.name).font(.headline)
            Text(item.detail).font(.caption).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }
}

struct MasterToggle: View {
    let state: ActivityState
    let item: ActivityState.Item
    let size: CGFloat

    var body: some View {
        Toggle(isOn: item.isOn, intent: SetLEDPowerIntent(on: !item.isOn, devices: state.entities(item))) { Text(item.name) }
            .toggleStyle(ItemStyle(item: item, size: size, showsName: false))
            .disabled(item.members.isEmpty)
    }
}

struct SlotRow: View {
    let state: ActivityState

    var body: some View {
        HStack(spacing: 6) {
            ForEach(state.slots) { item in
                Toggle(isOn: item.isOn, intent: SetLEDPowerIntent(on: !item.isOn, devices: state.entities(item))) { Text(item.name) }
                    .toggleStyle(ItemStyle(item: item, size: 30, showsName: true))
                    .disabled(item.members.isEmpty)
            }
        }
    }
}

private struct ItemStyle: ToggleStyle {
    let item: ActivityState.Item
    let size: CGFloat
    let showsName: Bool

    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 2) {
            LightBadge(icon: item.icon, color: item.color, isOn: configuration.isOn, size: size)
            if showsName { Text(item.name).font(.caption2).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity) }
        }
        .contentShape(.rect)
        .accessibilityElement()
        .accessibilityLabel(item.name)
    }
}

struct BrightnessButtons: View {
    let state: ActivityState
    let item: ActivityState.Item
    let showsValue: Bool

    var body: some View {
        HStack(spacing: 6) {
            // Aux limites, pâle mais actif : un bouton désactivé laisse passer le toucher, qui ouvrirait l'app.
            button("minus", -20, "Baisser la luminosité").opacity(item.isOn && item.brightness <= 1 ? 0.4 : 1)
            if showsValue {
                Text("\(item.brightness) %").font(.subheadline.weight(.semibold)).monospacedDigit().fixedSize().frame(minWidth: 46)
                    .contentTransition(.numericText(value: Double(item.brightness)))
                    .foregroundStyle(item.isOn ? .primary : .secondary)
            }
            button("plus", 20, "Monter la luminosité").opacity(item.isOn && item.brightness >= 100 ? 0.4 : 1)
        }
    }

    private func button(_ symbol: String, _ step: Int, _ label: String) -> some View {
        Button(intent: SetLEDBrightnessIntent(brightness: item.brightness.stepped(step), step: step, devices: state.entities(item))) {
            Image(systemName: symbol).font(.subheadline.weight(.bold))
                .frame(width: 36, height: 36)
                .background(state.look.accent.map { AnyShapeStyle($0.color.opacity(0.3)) } ?? AnyShapeStyle(.fill.secondary), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .disabled(!item.isOn)
        .accessibilityLabel(label)
        .accessibilityValue("\(item.brightness) %")
    }
}

struct SwatchRow: View {
    let state: ActivityState
    let main: ActivityState.Item
    var height = 26.0

    var body: some View {
        HStack(spacing: 6) {
            ForEach(state.swatches) { swatch in
                Group {
                    if swatch.id.hasPrefix("scene:") {
                        Button(intent: ActivateLEDSceneIntent(
                            scene: LEDSceneEntity(id: swatch.id, name: swatch.name, content: .effect(driverID: "", command: .null)), devices: state.entities(main)
                        )) { label(swatch) }
                    } else if let color = LEDColorEntity(code: swatch.id) {
                        Button(intent: SetLEDColorIntent(color: color, devices: state.entities(main))) { label(swatch) }
                    }
                }
                .buttonStyle(.plain)
                .disabled(main.members.isEmpty)
                .accessibilityLabel(swatch.name)
            }
        }
    }

    private func label(_ swatch: ActivityState.Swatch) -> some View {
        Capsule().fill(swatch.color.color)
            .strokeBorder(.primary.opacity(0.15))
            .overlay {
                if let symbol = swatch.symbol {
                    Image(systemName: symbol).font(.caption.weight(.semibold)).foregroundStyle(swatch.color.luminance > 0.18 ? .black : .white)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .contentShape(.capsule)
    }
}

// MARK: Dynamic Island

struct IslandLeading: View {
    let state: ActivityState

    var body: some View {
        if let main = state.main {
            switch state.look.island {
            case .full: Image(systemName: main.icon).font(.footnote).foregroundStyle(tint(main)).accessibilityLabel(main.name)
            case .dot: IslandDot(state: state)
            case .hidden: Color.clear.frame(width: 1, height: 1).accessibilityHidden(true)
            }
        }
    }

    private func tint(_ item: ActivityState.Item) -> Color { item.isOn ? item.color?.readable(onDark: true).color ?? .blue : .gray }
}

struct IslandTrailing: View {
    let state: ActivityState

    var body: some View {
        if let main = state.main, state.look.island == .full {
            Text(main.isOn ? "\(main.brightness) %" : "Éteint").font(.footnote.weight(.semibold)).monospacedDigit()
                .foregroundStyle(main.isOn ? .white : .gray)
        } else {
            Color.clear.frame(width: 1, height: 1).accessibilityHidden(true)
        }
    }
}

struct IslandDot: View {
    let state: ActivityState

    var body: some View {
        if let main = state.main, state.look.island != .hidden {
            Circle().fill(main.isOn ? main.color?.readable(onDark: true).color ?? .blue : .gray)
                .frame(width: 10, height: 10)
                .accessibilityElement()
                .accessibilityLabel("\(main.name), \(main.detail)")
        } else {
            Color.clear.frame(width: 1, height: 1).accessibilityHidden(true)
        }
    }
}

struct IslandBottom: View {
    let state: ActivityState

    var body: some View {
        if let main = state.main {
            VStack(spacing: 6) {
                if !state.slots.isEmpty { SlotRow(state: state) }
                // Les coins arrondis de l'île rogneraient les pastilles des bords.
                SwatchRow(state: state, main: main, height: 22).padding(.horizontal, 18)
            }
            .dynamicTypeSize(...DynamicTypeSize.large)
        }
    }
}
