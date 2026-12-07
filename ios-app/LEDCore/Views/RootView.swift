import SwiftUI

struct RootView: View {
    enum Page: String { case control, devices, settings }

    let model: AppModel
    @AppStorage("page") private var page = Page.control
    @State private var path: [HomeTarget] = []

    var body: some View {
        TabView(selection: $page) {
            Tab("Pilotage", systemImage: "lightbulb.led.fill", value: .control) { DashboardView(model: model, path: $path) { page = .devices } }
            Tab("Appareils", systemImage: "dot.radiowaves.left.and.right", value: .devices) { DevicesView(model: model) }
            Tab("Réglages", systemImage: "gearshape.fill", value: .settings) { SettingsView(model: model) }
        }
        // Widget touché hors de ses boutons.
        .onOpenURL { url in
            guard let id = SharedLights.id(url), model.home.tiles.contains(where: { $0.id == id }) else { return }
            page = .control
            path = [model.home.target(id)]
        }
        .modifier(AppTheme())
        .modifier(LiveColor { model.lighting.liveColor })
    }
}

private struct AppTheme: ViewModifier {
    var theme = ThemeManager()
    func body(content: Content) -> some View {
        content.tint(theme.accent).preferredColorScheme(theme.appearance.scheme)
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
