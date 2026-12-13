import SwiftUI

/// Réglages d'un appareil ou d'un groupe.
struct DeviceDetailView: View {
    enum Panel: String, CaseIterable, Identifiable {
        case color = "Couleur", white = "Blancs", effects = "Effets", scenes = "Scènes", schedules = "Horaires"
        var id: Self { self }
    }

    let model: AppModel
    let target: HomeTarget
    @AppStorage("panel") private var panel = Panel.color

    var body: some View {
        let status = TileStatus(model: model, target: target)
        ScrollView {
            VStack(spacing: 16) {
                BluetoothNotice(availability: model.bridge.availability)
                if let problem = model.lighting.problem { Label(problem, systemImage: "exclamationmark.triangle").font(.footnote).card() }
                Picker("Réglage", selection: $panel) { ForEach(Panel.allCases) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented)
                switch panel {
                case .color: ColorPanel(lighting: model.lighting)
                case .white: WhitePanel(lighting: model.lighting)
                case .effects: EffectsPanel(model: model)
                case .scenes: ScenesPanel(lighting: model.lighting)
                case .schedules: SchedulePanel(model: model, target: target)
                }
            }
            .padding()
        }
        .safeAreaBar(edge: .bottom) { MasterBar(lighting: model.lighting) }
        .background { ThemeBackground() }
        .navigationTitle(status.name)
        .navigationSubtitle(status.detail)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if case .device(let id) = target {
                NavigationLink { CalibrationView(model: model, id: id) } label: { Label("Étalonnage des couleurs", systemImage: "slider.horizontal.3") }
            }
        }
        .onAppear { model.lighting.setFocus(Set(model.home.members(target).map(\.id))) }
    }
}

/// Marche/arrêt et luminosité, toujours à portée de pouce.
private struct MasterBar: View {
    let lighting: LightingController
    @State private var taps = 0
    var theme = ThemeManager()

    var body: some View {
        let isOn = lighting.isOn
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    taps += 1
                    lighting.send(["type": "power", "on": .bool(!isOn)])
                } label: {
                    Image(systemName: "power").font(.title2.weight(.semibold)).frame(width: 56, height: 56)
                        .foregroundStyle(isOn ? theme.onAccent : .primary)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .glassEffect(isOn ? theme.chrome.tint(theme.accent).interactive() : theme.chrome.interactive(), in: .circle)
                .accessibilityLabel(isOn ? "Éteindre" : "Allumer")
                .sensoryFeedback(.impact(weight: .medium), trigger: taps)
                HStack(spacing: 12) {
                    Image(systemName: "sun.max.fill").accessibilityHidden(true)
                    let level = Binding { lighting.leader.brightness } set: { lighting.send(["type": "brightness", "value": .number($0.rounded())]) }
                    Slider(value: level, in: 1...100) { Text("Luminosité") }
                    Text("\(Int(lighting.leader.brightness)) %").font(.subheadline.weight(.semibold)).monospacedDigit()
                        .frame(minWidth: 48, alignment: .trailing).accessibilityHidden(true)
                }
                .padding(.horizontal, 18)
                .frame(height: 56)
                .glassEffect(theme.chrome)
            }
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
        .disabled(lighting.ready.isEmpty)
    }
}
