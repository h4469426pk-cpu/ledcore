import SwiftUI

/// Mode RGB Wave : un seul arc-en-ciel parcourt l'écran. La teinte dépend de la position et de l'heure,
/// si bien que l'onde passe d'un élément à l'autre sans coupure.
nonisolated enum Wave {
    /// Secondes pour un tour de couleurs, et points d'écran entre deux teintes identiques.
    static let period = 10.0, length = 1100.0

    static func color(at position: Double, _ date: Date) -> RGBColor {
        let turn = position / length - date.timeIntervalSinceReferenceDate / period
        return HSVColor(h: turn - turn.rounded(.down), s: 0.85, v: 1).rgb
    }

    /// Du coin supérieur gauche au coin inférieur droit.
    static func gradient(_ frame: CGRect, _ date: Date) -> LinearGradient {
        let start = frame.minX + frame.minY, span = frame.width + frame.height, steps = max(2, Int(span / 120))
        return LinearGradient(
            colors: (0...steps).map { color(at: start + span * Double($0) / Double(steps), date).color },
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
    }
}

/// Figé si l'utilisateur a demandé moins d'animations.
struct WaveGradient<Content: View>: View {
    @ViewBuilder let content: (LinearGradient) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            GeometryReader { proxy in content(Wave.gradient(proxy.frame(in: .global), context.date)) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct WaveBorder<Edge: Shape>: ViewModifier {
    let shape: Edge
    let sheen: Double
    @AppStorage("theme.wave") private var enabled = false

    func body(content: Content) -> some View {
        content.overlay {
            if enabled {
                WaveGradient { gradient in
                    ZStack {
                        shape.fill(gradient).opacity(sheen)
                        shape.stroke(gradient, lineWidth: 10).blur(radius: 5).opacity(0.8)
                        shape.stroke(gradient, lineWidth: 3)
                    }
                    .clipShape(shape)
                }
            }
        }
    }
}

extension View {
    /// Reflet et bordure lumineuse, seulement en mode RGB Wave.
    /// À poser avant `glassEffect` : un `GlassEffectContainer` dessine son verre par-dessus ce qui vient après.
    func waveBorder(_ shape: some Shape, sheen: Double = 0.12) -> some View { modifier(WaveBorder(shape: shape, sheen: sheen)) }
}
