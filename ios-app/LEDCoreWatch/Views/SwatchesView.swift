import SwiftUI
import WatchKit

/// Grandes pastilles : blancs, couleurs, puis favoris de l'iPhone.
struct SwatchesView: View {
    let model: AppModel
    let light: WatchLight
    private static let codes = ["white-2000", "white-7000", "FF0000", "FF6E00", "00DCFF", "0000FF", "8C00FF", "00FF00"]

    var body: some View {
        let presets = Self.codes.compactMap { LEDColorEntity(code: $0) }
        let favorites = model.lighting.favorites.compactMap { color in LEDColorEntity(code: color.hex).map { (entity: $0, name: "\(color.name) \(color.hex)") } }
        ScrollView {
            grid(presets.map { ($0, $0.name) })
            if !favorites.isEmpty {
                Text("Favoris").font(.headline).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8).accessibilityAddTraits(.isHeader)
                grid(favorites)
            }
            if let problem = model.sender.problem(light) { Text(problem).font(.caption2).foregroundStyle(.orange) }
        }
        .themedTitle("Couleurs")
    }

    private func grid(_ swatches: [(entity: LEDColorEntity, name: String)]) -> some View {
        let shown = light.devices.lazy.map(model.shortcuts.state).filter(\.isOn).compactMap(\.displayed).first
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(swatches, id: \.entity.id) { entity, name in
                let color = entity.preview, selected = shown == color
                Button {
                    WKInterfaceDevice.current().play(.click)
                    model.sender.send([["type": "power", "on": true], entity.command], to: light.devices)
                } label: {
                    Circle().fill(color.color)
                        // À l'écran, le blanc chaud ressemble à l'orange.
                        .overlay(alignment: .bottom) {
                            if let white = ["white-2000": "Chaud", "white-7000": "Froid"][entity.id] {
                                Text(white).font(.caption2.weight(.semibold)).foregroundStyle(.black).minimumScaleFactor(0.6).lineLimit(1).padding(.bottom, 7)
                            }
                        }
                        .overlay { if selected { Image(systemName: "checkmark").font(.headline).foregroundStyle(color.luminance > 0.18 ? .black : .white) } }
                        .overlay { Circle().strokeBorder(.white.opacity(0.25)) }
                        .aspectRatio(1, contentMode: .fit)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(name)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}
