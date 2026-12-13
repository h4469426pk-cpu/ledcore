import SwiftUI

/// Étalonnage d'une lampe : toutes les lampes montrent la même couleur d'essai, et les curseurs changent celle-ci en direct.
struct CalibrationView: View {
    typealias Reference = ColorCalibration.Reference

    let model: AppModel
    let id: UUID
    var intro: String?
    @State private var reference = Reference.white
    @State private var compare = true
    @State private var measuring = false
    /// Ce qu'affichaient les lampes avant les essais, rendu en quittant l'écran.
    @State private var before: [UUID: JSONValue?] = [:]
    var theme = ThemeManager()

    /// Couleurs sans réglage propre : elles mélangent les primaires, pour vérifier le résultat.
    private static let checks: [(name: String, color: RGBColor)] = [
        ("Jaune", RGBColor(r: 255, g: 255, b: 0)), ("Cyan", RGBColor(r: 0, g: 255, b: 255)),
        ("Magenta", RGBColor(r: 255, g: 0, b: 255)), ("Orange", RGBColor(r: 255, g: 128, b: 0)),
        ("Rose", RGBColor(r: 255, g: 105, b: 180)),
    ]

    var body: some View {
        Form {
            if let device = model.devices.device(id) { Group { sections(device) }.themedRows() }
        }
        .themedBackground()
        .navigationTitle("Étalonnage des couleurs")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { show(Self.color(reference)) }
        .onChange(of: reference) { show(Self.color($1)) }
        .onChange(of: compare) { show(Self.color(reference)) }
        .onDisappear(perform: restore)
        .sheet(isPresented: $measuring) {
            let name = model.devices.device(id)?.name ?? "cette lampe"
            let reference = reference
            CameraColorPicker(title: "Étalonner avec la caméra", steps: [
                "Visez la lumière d'une autre lampe, de préférence sur un mur blanc ou une feuille : c'est la référence.",
                "Visez de la même façon la lumière de « \(name) ».",
            ]) { measures in
                guard let device = model.devices.device(id) else { return }
                let next = (device.calibration ?? .neutral).matching(reference, target: measures[0], measured: measures[1])
                save(next, id)
            }
        }
    }

    @ViewBuilder private func sections(_ device: SavedDevice) -> some View {
        let calibration = device.calibration ?? .neutral
        if let intro { Section { Text(intro) } }
        Section {
            Picker("Couleur d'essai", selection: $reference) { ForEach(Reference.allCases) { Text($0.rawValue).tag($0) } }
                .pickerStyle(.segmented)
            Toggle("Même couleur sur les autres lampes", isOn: $compare)
        } header: {
            Text("Couleur d'essai")
        } footer: {
            Text(compare ? "Comparez « \(device.name) » aux autres lampes, qui affichent la même couleur." : "Seule « \(device.name) » affiche la couleur d'essai.")
        }
        Section {
            Button("Régler avec la caméra", systemImage: "camera.viewfinder") {
                compare = true
                measuring = true
            }
            .disabled(model.devices.devices.count < 2)
            channel("Rouge", \.r, .red, calibration, device.id)
            channel("Vert", \.g, .green, calibration, device.id)
            channel("Bleu", \.b, .blue, calibration, device.id)
            Button("Réinitialiser le \(reference.rawValue.lowercased())", systemImage: "arrow.uturn.backward") {
                var next = calibration
                next[keyPath: reference.key] = ColorCalibration.neutral[keyPath: reference.key]
                save(next, device.id)
            }
            .disabled(calibration[keyPath: reference.key] == ColorCalibration.neutral[keyPath: reference.key])
        } header: {
            Text("Réglage du \(reference.rawValue.lowercased())")
        } footer: {
            Text(Self.tip(reference) + " La caméra fait une première correction de teinte, à refaire au besoin ; la luminosité se règle à l'œil.")
        }
        Section {
            HStack {
                ForEach(Self.checks, id: \.name) { check in
                    Button { show(check.color) } label: {
                        Circle().fill(check.color.color).frame(width: 36, height: 36)
                            .overlay { Circle().strokeBorder(.secondary.opacity(0.4)) }
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Vérifier en \(check.name.lowercased())")
                }
            }
        } header: {
            Text("Vérifier")
        } footer: {
            Text("Ces couleurs mélangent les primaires : si elles se ressemblent aussi, l'étalonnage est bon.")
        }
        Section {
            Button("Tout réinitialiser", systemImage: "trash", role: .destructive) { save(nil, device.id) }
                .disabled(device.calibration == nil)
        }
    }

    private func channel(_ title: String, _ key: WritableKeyPath<RGBColor, Double>, _ tint: Color, _ calibration: ColorCalibration, _ id: UUID) -> some View {
        let path = reference.key.appending(path: key)
        let value = Binding { calibration[keyPath: path] } set: { (value: Double) in
            var next = calibration
            next[keyPath: path] = value.rounded()
            save(next, id)
        }
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text("\(Int(calibration[keyPath: path])) %").monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: value, in: 0...100) { Text(title) }.tint(tint)
        }
    }

    private func save(_ calibration: ColorCalibration?, _ id: UUID) {
        model.devices.setCalibration(id, calibration == .neutral ? nil : calibration)
    }

    private static func color(_ reference: Reference) -> RGBColor {
        switch reference {
        case .white: .white
        case .red: RGBColor(r: 255, g: 0, b: 0)
        case .green: RGBColor(r: 0, g: 255, b: 0)
        case .blue: RGBColor(r: 0, g: 0, b: 255)
        }
    }

    private static func tip(_ reference: Reference) -> String {
        switch reference {
        case .white: "Dose chaque canal pour toutes les couleurs. Blanc trop bleu : baissez le bleu. Trop jaune : baissez le rouge et le vert. Plus lumineux que les autres : baissez les trois."
        case .red: "Ce que la lampe allume pour du rouge. Rouge qui tire vers l'orange : baissez le vert. Vers le rose : baissez le bleu."
        case .green: "Ce que la lampe allume pour du vert. Vert qui tire vers le jaune : baissez le rouge, ou ajoutez un peu de bleu."
        case .blue: "Ce que la lampe allume pour du bleu. Bleu qui tire vers le violet : baissez le rouge. Trop pâle : baissez le vert."
        }
    }

    /// Même luminosité partout, pour comparer ; la lampe étalonnée applique aussitôt son réglage.
    private func show(_ color: RGBColor) {
        let ids = compare ? Set(model.devices.devices.map(\.id)) : [id]
        for device in model.devices.devices where ids.contains(device.id) && before[device.id] == nil { before[device.id] = .some(device.state) }
        model.lighting.send(["type": "brightness", "value": 100], to: ids)
        model.lighting.send(["type": "color", "r": .number(color.r), "g": .number(color.g), "b": .number(color.b)], to: ids)
    }

    private func restore() {
        for (id, state) in before {
            for command in LightState(state).commands { model.lighting.send(command, to: [id]) }
        }
        before = [:]
    }
}
