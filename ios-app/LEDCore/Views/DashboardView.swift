import SwiftUI

struct DashboardView: View {
    enum Panel: String, CaseIterable, Identifiable {
        case color = "Couleur", white = "Blancs", effects = "Effets", scenes = "Scènes"
        var id: Self { self }
    }

    let model: AppModel
    @AppStorage("panel") private var panel = Panel.color
    @State private var showDevices = false

    var body: some View {
        NavigationStack {
            Group {
                if model.devices.devices.isEmpty {
                    ContentUnavailableView {
                        Label("Aucun appareil", systemImage: "lightbulb.led")
                    } description: {
                        Text("Ajoutez votre barre ou vos rubans pour les piloter.")
                    } actions: {
                        Button("Ajouter un appareil") { showDevices = true }.prominent()
                    }
                } else {
                    controls
                }
            }
            .background { ThemeBackground() }
            .navigationTitle("LEDCore")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Appareils", systemImage: "plus") { showDevices = true } }
            .sheet(isPresented: $showDevices) { DevicesView(model: model) }
        }
    }

    private var controls: some View {
        ScrollView {
            VStack(spacing: 16) {
                BluetoothNotice(availability: model.bridge.availability)
                if let problem = model.lighting.problem {
                    Label(problem, systemImage: "exclamationmark.triangle").font(.footnote).card()
                }
                Picker("Réglage", selection: $panel) { ForEach(Panel.allCases) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented)
                switch panel {
                case .color: ColorPanel(lighting: model.lighting)
                case .white: WhitePanel(lighting: model.lighting)
                case .effects: EffectsPanel(model: model)
                case .scenes: ScenesPanel(lighting: model.lighting)
                }
            }
            .padding()
        }
        .safeAreaBar(edge: .top) { DeviceBar(model: model) }
        .safeAreaBar(edge: .bottom) { MasterBar(lighting: model.lighting) }
    }
}

/// Choix du groupe : un appareil, plusieurs, ou tous.
private struct DeviceBar: View {
    let model: AppModel

    var body: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    if model.devices.devices.count > 1 {
                        DeviceChip(name: "Tous", detail: nil, state: nil, selected: model.lighting.isEverything) { model.lighting.selectAll() }
                    }
                    ForEach(model.devices.devices) { device in
                        let link = model.bridge.links[device.id] ?? .disconnected
                        DeviceChip(
                            name: device.name, detail: link == .ready ? nil : link.label, state: LightState(device.state),
                            selected: !model.lighting.isEverything && model.lighting.selection.contains(device.id)
                                || model.devices.devices.count == 1
                        ) { model.lighting.toggle(device.id) }
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 6)
            }
        }
        .scrollIndicators(.hidden)
    }
}

private struct DeviceChip: View {
    let name: String
    let detail: String?
    let state: LightState?
    let selected: Bool
    let action: () -> Void
    var theme = ThemeManager()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let state { LampDot(state: state, online: detail == nil) }
                VStack(alignment: .leading, spacing: 0) {
                    Text(name).font(.subheadline.weight(.semibold))
                    if let detail { Text(detail).font(.caption2) }
                }
                .lineLimit(1)
            }
            .foregroundStyle(selected ? theme.onAccent : .primary)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(selected ? theme.chrome.tint(theme.accent).interactive() : theme.chrome.interactive())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Ce que montre l'appareil : sa couleur, un arc-en-ciel pour un effet matériel, un cercle vide s'il est éteint.
private struct LampDot: View {
    let state: LightState
    let online: Bool

    var body: some View {
        let fill: AnyShapeStyle = if !online || state.power == false { AnyShapeStyle(.clear) }
            else if let color = state.displayed { AnyShapeStyle(color.color) }
            else { AnyShapeStyle(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center)) }
        Circle().fill(fill).stroke(.primary.opacity(0.5), lineWidth: 1).frame(width: 16, height: 16)
            .accessibilityLabel(!online ? "Hors ligne" : state.power == false ? "Éteint" : "Allumé")
    }
}

/// Marche/arrêt et luminosité du groupe, toujours à portée de pouce.
private struct MasterBar: View {
    let lighting: LightingController
    var theme = ThemeManager()

    var body: some View {
        let isOn = lighting.isOn
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Button { lighting.send(["type": "power", "on": .bool(!isOn)]) } label: {
                    Image(systemName: "power").font(.title2.weight(.semibold)).frame(width: 56, height: 56)
                        .foregroundStyle(isOn ? theme.onAccent : .primary)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .glassEffect(isOn ? theme.chrome.tint(theme.accent).interactive() : theme.chrome.interactive(), in: .circle)
                .accessibilityLabel(isOn ? "Éteindre" : "Allumer")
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
