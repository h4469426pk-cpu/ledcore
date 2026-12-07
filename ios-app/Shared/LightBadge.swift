import SwiftUI
import WidgetKit

/// Aplat rond des widgets et de la Live Activity.
struct LightBadge: View {
    let icon: String
    let color: RGBColor?
    let isOn: Bool
    let size: CGFloat
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        // Bleu système : groupe, effet de l'appareil, ou couleur pas encore connue.
        Image(systemName: icon)
            .font(.system(size: size * 0.42, weight: .medium))
            .foregroundStyle(!isOn ? AnyShapeStyle(.secondary) : mode == .fullColor ? AnyShapeStyle((color?.luminance ?? 0) > 0.18 ? Color.black : .white) : AnyShapeStyle(.primary))
            .frame(width: size, height: size)
            .background {
                // Écran d'accueil teinté : iOS ne garde que l'opacité, une pastille pleine cacherait son icône.
                if !isOn { Circle().fill(.fill.secondary) }
                else if mode == .fullColor { Circle().fill(color?.color ?? .blue) }
                else { Circle().fill(.primary.opacity(0.4)).widgetAccentable() }
            }
            // Une LED blanche resterait invisible sur un fond clair.
            .overlay { if isOn { Circle().strokeBorder(.primary.opacity(0.12)) } }
    }
}
