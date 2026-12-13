import SwiftUI

struct ColorPanel: View {
    enum Mode: String, CaseIterable, Identifiable {
        case wheel = "Roue", hsv = "HSV", rgb = "RGB"
        var id: Self { self }
    }

    let lighting: LightingController
    @State private var mode = Mode.wheel
    /// Gardée ici : repasser par RGB perdrait la teinte d'un gris et la saturation du noir.
    @State private var hsv = HSVColor(h: 0, s: 1, v: 1)
    @State private var picking = false

    private static let swatches = [
        RGBColor(r: 255, g: 0, b: 0), RGBColor(r: 255, g: 110, b: 0), RGBColor(r: 255, g: 220, b: 0), RGBColor(r: 0, g: 255, b: 0),
        RGBColor(r: 0, g: 220, b: 255), RGBColor(r: 0, g: 0, b: 255), RGBColor(r: 255, g: 0, b: 200),
    ]

    var body: some View {
        VStack(spacing: 18) {
            Picker("Sélecteur", selection: $mode) { ForEach(Mode.allCases) { Text($0.rawValue).tag($0) } }
                .pickerStyle(.segmented)
            switch mode {
            case .wheel:
                ColorWheel(hue: slider(\.h), saturation: slider(\.s)).frame(maxWidth: 270).frame(maxWidth: .infinity)
            case .hsv:
                LabeledSlider(title: "Teinte", value: scaled(\.h, 360), range: 0...360, unit: "°")
                LabeledSlider(title: "Saturation", value: scaled(\.s, 100), range: 0...100)
                LabeledSlider(title: "Valeur", value: scaled(\.v, 100), range: 0...100)
            case .rgb:
                LabeledSlider(title: "Rouge", value: channel(\.r), range: 0...255, unit: "").tint(.red)
                LabeledSlider(title: "Vert", value: channel(\.g), range: 0...255, unit: "").tint(.green)
                LabeledSlider(title: "Bleu", value: channel(\.b), range: 0...255, unit: "").tint(.blue)
            }
            HStack {
                RoundedRectangle(cornerRadius: 8).fill(hsv.rgb.color).frame(width: 44, height: 28).accessibilityHidden(true)
                Text(hsv.rgb.hex).monospaced().textSelection(.enabled).accessibilityLabel("Couleur \(hsv.rgb.hex)")
                Spacer()
                Button("Couleur d'un objet", systemImage: "camera.viewfinder") { picking = true }
                    .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
                let saved = lighting.favorites.contains(hsv.rgb)
                Button(saved ? "Retirer des favoris" : "Ajouter aux favoris", systemImage: saved ? "star.fill" : "star") { lighting.toggleFavorite(hsv.rgb) }
                    .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
            }
            swatches(Self.swatches)
            if !lighting.favorites.isEmpty { ScrollView(.horizontal) { swatches(lighting.favorites) }.scrollIndicators(.hidden) }
        }
        .card()
        .sheet(isPresented: $picking) {
            CameraColorPicker(title: "Couleur d'un objet", steps: ["Visez l'objet avec le cercle, sous un bon éclairage."]) { colors in
                let color = colors[0].vivid
                hsv = HSVColor(color)
                lighting.send(color)
            }
        }
        .onChange(of: lighting.leader.rgb, initial: true) { _, rgb in
            if rgb != hsv.rgb { hsv = HSVColor(rgb) }
        }
    }

    private func swatches(_ colors: [RGBColor]) -> some View {
        HStack(spacing: 0) {
            ForEach(colors, id: \.self) { swatch in
                Button { apply(HSVColor(swatch)) } label: {
                    Circle().fill(swatch.color).overlay { Circle().strokeBorder(.primary.opacity(0.2)) }
                        .frame(width: 32, height: 32).frame(maxWidth: .infinity, minHeight: 44).frame(minWidth: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Couleur \(swatch.hex)")
            }
        }
    }

    private func apply(_ color: HSVColor) {
        hsv = color
        lighting.send(color.rgb)
    }
    private func slider(_ key: WritableKeyPath<HSVColor, Double>) -> Binding<Double> { scaled(key, 1) }
    private func scaled(_ key: WritableKeyPath<HSVColor, Double>, _ factor: Double) -> Binding<Double> {
        Binding { hsv[keyPath: key] * factor } set: { value in
            var next = hsv
            next[keyPath: key] = value / factor
            // Une valeur nulle (LED noires) rendrait la roue sans effet visible.
            if mode == .wheel, next.v == 0 { next.v = 1 }
            apply(next)
        }
    }
    private func channel(_ key: WritableKeyPath<RGBColor, Double>) -> Binding<Double> {
        Binding { hsv.rgb[keyPath: key] } set: { value in
            var next = hsv.rgb
            next[keyPath: key] = value
            apply(HSVColor(next))
        }
    }
}

/// Teinte sur l'angle, saturation sur le rayon.
struct ColorWheel: View {
    @Binding var hue: Double
    @Binding var saturation: Double

    var body: some View {
        GeometryReader { proxy in
            let radius = min(proxy.size.width, proxy.size.height) / 2
            let center = CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)
            let angle = hue * 2 * .pi
            ZStack {
                Circle().fill(AngularGradient(
                    colors: stride(from: 0.0, through: 1, by: 1 / 12).map { HSVColor(h: $0, s: 1, v: 1).rgb.color }, center: .center
                ))
                Circle().fill(RadialGradient(colors: [.white, .white.opacity(0)], center: .center, startRadius: 0, endRadius: radius))
                Circle()
                    .fill(HSVColor(h: hue, s: saturation, v: 1).rgb.color)
                    .stroke(.white, lineWidth: 3)
                    .frame(width: 32, height: 32)
                    .shadow(radius: 3)
                    .position(x: center.x + cos(angle) * saturation * radius, y: center.y + sin(angle) * saturation * radius)
            }
            .contentShape(.circle)
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let x = drag.location.x - center.x, y = drag.location.y - center.y
                let turn = atan2(y, x) / (2 * .pi)
                // La saturation d'abord : chaque liaison envoie une couleur, la dernière est la bonne.
                saturation = min(1, hypot(x, y) / radius)
                hue = turn < 0 ? turn + 1 : turn
            })
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel("Roue chromatique, teinte")
        .accessibilityValue("\(Int(hue * 360)) degrés, saturation \(Int(saturation * 100)) %")
        .accessibilityAdjustableAction { direction in
            let step = direction == .increment ? 1.0 / 24 : -1.0 / 24
            hue = (hue + step + 1).truncatingRemainder(dividingBy: 1)
        }
    }
}

struct WhitePanel: View {
    let lighting: LightingController
    @State private var kelvin = 4000.0

    private static let presets: [(String, Double)] = [("Bougie", 1800), ("Chaud", 2000), ("Neutre", 4000), ("Froid", 7000)]

    var body: some View {
        VStack(spacing: 18) {
            RoundedRectangle(cornerRadius: 16)
                .fill(LinearGradient(colors: [1800, 3000, 4800, 7000].map { RGBColor.white(kelvin: $0).color }, startPoint: .leading, endPoint: .trailing))
                .frame(height: 56)
                .accessibilityHidden(true)
            LabeledSlider(title: "Température", value: Binding { kelvin } set: { apply($0) }, range: 1800...7000, unit: "K")
            HStack {
                ForEach(Self.presets, id: \.0) { name, value in
                    Button { apply(value) } label: { Text(name).frame(maxWidth: .infinity) }
                }
            }
            .buttonStyle(.bordered)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .card()
        .onAppear { if case .white(let value) = lighting.leader.look { kelvin = value } }
    }

    private func apply(_ value: Double) {
        kelvin = value
        lighting.send(["type": "white", "kelvin": .number(value.rounded())])
    }
}
