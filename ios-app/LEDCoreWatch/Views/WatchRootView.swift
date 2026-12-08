import SwiftUI
import WatchKit

struct WatchRootView: View {
    let model: AppModel
    @State private var path: [UUID] = []

    var body: some View {
        NavigationStack(path: $path) {
            LightList(model: model)
                .themedTitle("LEDCore")
                .navigationDestination(for: UUID.self) { WatchDeviceDetailView(model: model, id: $0) }
        }
        // Widget touché hors de son bouton, ou complication du cadran.
        .onOpenURL { url in
            if let id = SharedLights.id(url), model.lights.contains(where: { $0.id == id }) { path = [id] }
        }
        .modifier(WatchTheme())
        .modifier(LiveColor { model.liveColor })
    }
}

private struct WatchTheme: ViewModifier {
    var theme = ThemeManager()
    func body(content: Content) -> some View { content.tint(theme.accent) }
}

private struct ThemedTitle: ViewModifier {
    let title: String
    var theme = ThemeManager()
    func body(content: Content) -> some View {
        content
            .navigationTitle { Text(title).foregroundStyle(theme.accent) }
            .containerBackground(for: .navigation) { ThemeBackground() }
    }
}

extension View {
    /// Titre et fond du thème.
    func themedTitle(_ title: String) -> some View { modifier(ThemedTitle(title: title)) }
}

private struct LightList: View {
    let model: AppModel

    var body: some View {
        let lights = model.lights
        Group {
            if lights.isEmpty {
                ContentUnavailableView(
                    model.isConfigured ? "Aucun appareil" : "En attente de l'iPhone", systemImage: "iphone",
                    description: Text(model.isConfigured ? "Ajoutez vos LED dans LEDCore sur l'iPhone." : "Ouvrez LEDCore sur l'iPhone : vos LED arriveront ici.")
                )
            } else {
                ScrollView {
                    GlassEffectContainer(spacing: 4) {
                        VStack(spacing: 8) { ForEach(lights) { LightTile(model: model, light: $0) } }
                    }
                    NavigationLink { PairingView(model: model) } label: { Label("Sans iPhone", systemImage: "iphone.slash") }
                        .buttonStyle(.glass)
                        .padding(.top, 8)
                }
            }
        }
    }
}

/// Toucher l'icône allume ou éteint ; toucher le reste ouvre les réglages.
private struct LightTile: View {
    let model: AppModel
    let light: WatchLight

    var body: some View {
        let states = light.devices.map(model.shortcuts.state), lit = states.filter(\.isOn), isOn = !lit.isEmpty
        let problem = model.sender.problem(light)
        HStack(spacing: 0) {
            Button {
                WKInterfaceDevice.current().play(.click)
                model.sender.setPower(!isOn, of: light)
            } label: {
                LightBadge(icon: light.icon, color: lit.lazy.compactMap(\.displayed).first, isOn: isOn, size: 40)
                    .padding(.leading, 10).padding(.trailing, 8)
                    .frame(minHeight: 60)
                    .contentShape(.rect)
            }
            .accessibilityLabel(light.name)
            .accessibilityValue(isOn ? "Allumé" : "Éteint")
            .accessibilityHint(isOn ? "Éteint" : "Allume")
            NavigationLink(value: light.id) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(light.name).font(.headline).lineLimit(2).minimumScaleFactor(0.8)
                    if problem != nil { Label("Pas de réponse", systemImage: "exclamationmark.triangle.fill").font(.caption2) }
                    else { Text(status(lit, of: states.count)).font(.caption2) }
                }
                .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                .padding(.trailing, 10)
                .contentShape(.rect)
            }
            .accessibilityLabel("Réglages de \(light.name)")
            .accessibilityValue(problem ?? status(lit, of: states.count))
        }
        .buttonStyle(.plain)
        .tileGlass(isOn: isOn, cornerRadius: 22)
    }

    private func status(_ lit: [LightState], of count: Int) -> String {
        guard let first = lit.first else { return "Éteint" }
        return count > 1 ? "\(lit.count) sur \(count)" : "\(Int(first.brightness.rounded())) %"
    }
}
