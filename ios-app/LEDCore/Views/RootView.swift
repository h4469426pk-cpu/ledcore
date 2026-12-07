import SwiftUI

struct RootView: View {
    enum Page: String { case control, console, lab, settings }

    let model: AppModel
    @AppStorage("page") private var page = Page.control

    var body: some View {
        TabView(selection: $page) {
            Tab("Pilotage", systemImage: "lightbulb.led.fill", value: .control) { DashboardView(model: model) }
            Tab("Console", systemImage: "waveform.path.ecg", value: .console) { ConsoleView(model: model) }
            Tab("Labo", systemImage: "testtube.2", value: .lab) { LabView(model: model) }
            Tab("Réglages", systemImage: "gearshape.fill", value: .settings) { SettingsView(model: model) }
        }
        .modifier(AppTheme())
        .modifier(LiveColor(lighting: model.lighting))
    }
}

private struct AppTheme: ViewModifier {
    var theme = ThemeManager()
    func body(content: Content) -> some View {
        content.tint(theme.accent).preferredColorScheme(theme.appearance.scheme)
    }
}

/// Relève la couleur des LED deux fois par seconde : assez pour suivre un effet sans redessiner l'app à chaque trame.
private struct LiveColor: ViewModifier {
    let lighting: LightingController
    @AppStorage("theme.chameleon") private var enabled = false
    @State private var color: RGBColor?

    func body(content: Content) -> some View {
        content
            .environment(\.liveColor, color)
            .task(id: enabled) {
                while !Task.isCancelled {
                    let next = enabled ? lighting.liveColor : nil
                    if next != color { withAnimation(.smooth(duration: 0.5)) { color = next } }
                    guard enabled else { return }
                    try? await Task.sleep(for: .milliseconds(500))
                }
            }
    }
}

extension BLEBridge.Link {
    var label: String {
        switch self {
        case .disconnected: "Déconnecté"
        case .connecting: "Connexion…"
        case .ready: "Connecté"
        case .retrying(let attempt): "Nouvel essai (\(attempt))"
        case .failed(let reason): reason
        }
    }
}

struct BluetoothNotice: View {
    let availability: BLEAvailability

    var body: some View {
        switch availability {
        case .poweredOff: Label("Le Bluetooth est éteint.", systemImage: "exclamationmark.triangle")
        case .unauthorized: Label("Autorisez le Bluetooth dans Réglages > Apps > LEDCore.", systemImage: "exclamationmark.triangle")
        case .unsupported: Label("Cet appareil n'a pas de Bluetooth.", systemImage: "exclamationmark.triangle")
        default: EmptyView()
        }
    }
}

/// Curseur avec titre et valeur, commun à tous les écrans.
struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var unit = "%"

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(title) { Text("\(Int(value.rounded())) \(unit)").monospacedDigit() }.font(.subheadline)
            Slider(value: $value, in: range) { Text(title) }
                .accessibilityValue("\(Int(value.rounded())) \(unit)")
        }
    }
}
