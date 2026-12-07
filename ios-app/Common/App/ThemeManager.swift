import SwiftUI

enum ThemeAppearance: String, CaseIterable, Identifiable {
    case system, crystal, smoke, oled
    var id: Self { self }
    var label: String {
        switch self {
        case .system: "Système"
        case .crystal: "Clair Cristal"
        case .smoke: "Sombre Fumé"
        case .oled: "Noir Absolu OLED"
        }
    }
    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .crystal: .light
        case .smoke, .oled: .dark
        }
    }
}

enum GlassOpacity: String, CaseIterable, Identifiable {
    case standard, clear, frosted
    var id: Self { self }
    var label: String {
        switch self {
        case .standard: "Standard"
        case .clear: "Cristal Pur"
        case .frosted: "Givré"
        }
    }
}

enum ThemePalette: String, CaseIterable, Identifiable {
    case neutral, cyber, studio, emerald
    var id: Self { self }
    var label: String {
        switch self {
        case .neutral: "Neutre"
        case .cyber: "Cyber Gaming"
        case .studio: "Régie Studio"
        case .emerald: "Émeraude"
        }
    }
    /// Accent, puis seconde lueur du fond.
    var colors: (RGBColor, RGBColor) {
        switch self {
        case .neutral: (RGBColor(r: 70, g: 130, b: 230), RGBColor(r: 140, g: 150, b: 170))
        case .cyber: (RGBColor(r: 255, g: 45, b: 170), RGBColor(r: 0, g: 210, b: 255))
        case .studio: (RGBColor(r: 255, g: 150, b: 40), RGBColor(r: 190, g: 60, b: 40))
        case .emerald: (RGBColor(r: 20, g: 185, b: 120), RGBColor(r: 30, g: 120, b: 150))
        }
    }
}

/// Mode RGB Wave : comme Caméléon, mais la couleur parcourt l'arc-en-ciel au lieu de suivre les LED.
nonisolated enum Wave {
    /// Secondes pour un tour de couleurs.
    static let period = 10.0

    static func color(_ date: Date) -> RGBColor {
        let turn = date.timeIntervalSinceReferenceDate / period
        return HSVColor(h: turn - turn.rounded(.down), s: 0.85, v: 1).rgb
    }
}

extension EnvironmentValues {
    /// Couleur imposée par un mode dynamique : celle des LED (Caméléon) ou de l'arc-en-ciel (RGB Wave). nil : la palette.
    @Entry var liveColor: RGBColor?
}

/// Source unique du style de l'app. Chaque vue en déclare un exemplaire et suit ainsi les réglages.
struct ThemeManager: DynamicProperty {
    @AppStorage("theme.appearance") var appearance = ThemeAppearance.oled
    @AppStorage("theme.glass") var opacity = GlassOpacity.clear
    @AppStorage("theme.palette") var palette = ThemePalette.studio
    @AppStorage("theme.chameleon") var chameleon = false
    @AppStorage("theme.wave") var wave = false
    @Environment(\.liveColor) private var liveColor
    @Environment(\.colorScheme) private var scheme

    #if os(watchOS)
    /// La montre n'a pas d'apparence claire : Clair Cristal y garde seulement ses lueurs.
    var isDark: Bool { true }
    #else
    var isDark: Bool { (appearance.scheme ?? scheme) == .dark }
    #endif

    private var accentRGB: RGBColor { (liveColor ?? palette.colors.0).readable(onDark: isDark) }
    var accent: Color { accentRGB.color }
    /// Texte posé sur l'accent.
    var onAccent: Color { accentRGB.luminance > 0.18 ? .black : .white }

    var glow: (Color, Color) {
        guard let liveColor else { return (palette.colors.0.color, palette.colors.1.color) }
        return (liveColor.color, liveColor.mixed(with: palette.colors.1, 0.4).color)
    }

    /// Verre des commandes flottantes. Les barres système suivent le réglage Liquid Glass d'iOS.
    var chrome: Glass {
        switch opacity {
        case .standard: .regular
        case .clear: .clear
        case .frosted: .regular.tint(isDark ? .black.opacity(0.45) : .white.opacity(0.6))
        }
    }

    /// Fond des cartes et des lignes : le contenu, lui, n'est pas en verre.
    var surface: AnyShapeStyle {
        if appearance == .oled {
            let level = switch opacity { case .clear: 0.05; case .standard: 0.1; case .frosted: 0.16 }
            return AnyShapeStyle(Color(white: level))
        }
        return switch opacity {
        case .standard: AnyShapeStyle(.regularMaterial)
        case .clear: AnyShapeStyle(.ultraThinMaterial)
        case .frosted: AnyShapeStyle(.ultraThickMaterial)
        }
    }
}

/// Caméléon : relève la couleur des LED deux fois par seconde, assez pour suivre un effet sans redessiner l'app à chaque trame.
/// RGB Wave : une teinte par seconde, l'animation fait le reste.
struct LiveColor: ViewModifier {
    /// Couleur des LED allumées.
    let source: () -> RGBColor?
    @AppStorage("theme.chameleon") private var chameleon = false
    @AppStorage("theme.wave") private var wave = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var color: RGBColor?

    func body(content: Content) -> some View {
        content
            .environment(\.liveColor, color)
            .task(id: [chameleon, wave, reduceMotion]) {
                while !Task.isCancelled {
                    let next = wave ? Wave.color(.now) : chameleon ? source() : nil
                    if next != color { withAnimation(wave ? .linear(duration: 1) : .smooth(duration: 0.5)) { color = next } }
                    guard chameleon || wave, !(wave && reduceMotion) else { return }
                    try? await Task.sleep(for: .milliseconds(wave ? 1000 : 500))
                }
            }
    }
}

struct ThemeBackground: View {
    var theme = ThemeManager()

    var body: some View {
        ZStack {
            switch theme.appearance {
            case .oled: Color.black
            case .smoke: Color(white: 0.1)
            #if os(watchOS)
            case .crystal, .system: Color(white: 0.13)
            #else
            case .crystal: Color(white: 0.97)
            case .system: Color(.systemGroupedBackground)
            #endif
            }
            // Le noir absolu éteint les pixels : pas de lueur.
            if theme.appearance != .oled {
                #if os(watchOS)
                // Petit écran : les titres passent sur les lueurs.
                let strength = 0.35, radius = 170.0
                #else
                let strength = theme.isDark ? 0.4 : 0.3, radius = 460.0
                #endif
                RadialGradient(colors: [theme.glow.0.opacity(strength), .clear], center: .topLeading, startRadius: 0, endRadius: radius)
                RadialGradient(colors: [theme.glow.1.opacity(strength), .clear], center: .bottomTrailing, startRadius: 0, endRadius: radius + 60)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

private struct Card: ViewModifier {
    var theme = ThemeManager()
    func body(content: Content) -> some View {
        content
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surface, in: .rect(cornerRadius: 24))
    }
}

private struct ThemedRows: ViewModifier {
    var theme = ThemeManager()
    #if os(watchOS)
    /// Chaque ligne y est une carte séparée.
    private let shape = RoundedRectangle(cornerRadius: 18)
    #else
    private let shape = Rectangle()
    #endif
    func body(content: Content) -> some View { content.listRowBackground(shape.fill(theme.surface)) }
}

/// Bouton principal : le texte reste lisible même quand l'accent vient d'une LED jaune ou blanche.
private struct Prominent: ViewModifier {
    var theme = ThemeManager()
    func body(content: Content) -> some View { content.buttonStyle(.glassProminent).foregroundStyle(theme.onAccent) }
}

/// Allumée : verre clair. Éteinte : verre sombre. Quelle que soit l'apparence de l'app.
/// Pas de verre interactif : il avale le premier toucher dans le menu d'appui long.
private struct TileGlass: ViewModifier {
    let isOn: Bool
    let cornerRadius: CGFloat
    var theme = ThemeManager()
    func body(content: Content) -> some View {
        content
            .foregroundStyle(isOn ? .black : .white)
            .glassEffect(theme.chrome.tint(isOn ? .white.opacity(theme.isDark ? 0.85 : 0.65) : .black.opacity(theme.isDark ? 0.35 : 0.6)), in: .rect(cornerRadius: cornerRadius))
            .environment(\.colorScheme, isOn ? .light : .dark)
    }
}

extension View {
    func tileGlass(isOn: Bool, cornerRadius: CGFloat = 24) -> some View { modifier(TileGlass(isOn: isOn, cornerRadius: cornerRadius)) }
    func card() -> some View { modifier(Card()) }
    /// À poser sur le contenu d'une liste.
    func themedRows() -> some View { modifier(ThemedRows()) }
    /// À poser sur la liste elle-même.
    func themedBackground() -> some View { scrollContentBackground(.hidden).background { ThemeBackground() } }
    func prominent() -> some View { modifier(Prominent()) }
}
