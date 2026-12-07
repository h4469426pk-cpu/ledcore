import SwiftUI
import WatchKit

/// Luminosité à la couronne. Couleurs, scènes et horloge s'ouvrent depuis la barre du bas : rien ne défile ici.
struct WatchDeviceDetailView: View {
    let model: AppModel
    let id: UUID

    var body: some View {
        if let light = model.lights.first(where: { $0.id == id }), !light.devices.isEmpty {
            BrightnessDial(model: model, light: light)
                .themedTitle(light.name)
                .toolbar {
                    // watchOS remplit ces boutons avec la teinte : en accent, l'icône y disparaîtrait.
                    ToolbarItemGroup(placement: .bottomBar) {
                        Group {
                            NavigationLink { SwatchesView(model: model, light: light) } label: { Image(systemName: "paintpalette.fill") }
                                .accessibilityLabel("Couleurs et blancs")
                            NavigationLink { ScenesView(model: model, light: light) } label: { Image(systemName: "sparkles") }
                                .accessibilityLabel("Scènes et effets")
                            NavigationLink { ClockView(model: model, id: id) } label: { Image(systemName: "clock.fill") }
                                .accessibilityLabel("Horloge")
                        }
                        .tint(.white.opacity(0.15))
                        .foregroundStyle(.white)
                    }
                }
        } else {
            ContentUnavailableView("Appareil retiré", systemImage: "lightbulb.slash")
        }
    }
}

private struct BrightnessDial: View {
    let model: AppModel
    let light: WatchLight
    var theme = ThemeManager()
    @State private var level = 0.0
    @State private var isTurning = false
    @FocusState private var isFocused: Bool

    private var states: [LightState] { light.devices.map(model.shortcuts.state) }
    /// Valeur connue, 0 si tout est éteint.
    private var actual: Int { states.contains(where: \.isOn) ? model.shortcuts.brightness(light.devices) : 0 }
    private var color: Color { states.lazy.filter(\.isOn).compactMap(\.displayed).first?.color ?? theme.accent }

    var body: some View {
        let shown = Int(level.rounded()), problem = model.sender.problem(light)
        VStack(spacing: 4) {
            Button { toggle() } label: {
                ZStack {
                    Circle().stroke(.white.opacity(0.15), lineWidth: 9)
                    Circle().trim(from: 0, to: level / 100)
                        .stroke(color, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Image(systemName: "power").font(.caption.weight(.semibold))
                        Text(shown == 0 ? "Éteint" : "\(shown) %")
                            .font(.system(.title2, design: .rounded, weight: .semibold)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .padding(14)
                }
                .padding(7)
                .aspectRatio(1, contentMode: .fit)
                .glassEffect(theme.chrome, in: .circle)
                .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .focusable()
            .focused($isFocused)
            .digitalCrownRotation(
                detent: Binding { level } set: { turn(to: $0) }, from: 0, through: 100, by: 1, sensitivity: .high,
                isContinuous: false, isHapticFeedbackEnabled: true, onChange: { _ in isTurning = true }, onIdle: { isTurning = false }
            )
            .accessibilityLabel("Luminosité de \(light.name)")
            .accessibilityValue(shown == 0 ? "Éteint" : "\(shown) %")
            .accessibilityHint("Toucher allume ou éteint")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: turn(to: min(100, level + 10))
                case .decrement: turn(to: max(0, level - 10))
                @unknown default: break
                }
            }
            if let problem { Text(problem).font(.caption2).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center).foregroundStyle(.orange) }
        }
        .onAppear {
            level = Double(actual)
            isFocused = true
        }
        // Changement venu d'ailleurs : iPhone, autre écran, ou échec de l'envoi.
        .onChange(of: actual) { if !isTurning { level = Double(actual) } }
        .onChange(of: isTurning) { if !isTurning, model.sender.isIdle(light.devices.map(\.id)) { level = Double(actual) } }
    }

    private func turn(to value: Double) {
        let next = Int(value.rounded()), changed = next != Int(level.rounded())
        level = value
        if changed { model.sender.setBrightness(next, of: light) }
    }

    private func toggle() {
        WKInterfaceDevice.current().play(.click)
        model.sender.setPower(actual == 0, of: light)
    }
}
