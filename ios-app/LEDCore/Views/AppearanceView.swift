import SwiftUI

/// Tout ce qui change l'aspect de l'app, sous un aperçu toujours visible.
struct AppearanceView: View {
    var theme = ThemeManager()

    var body: some View {
        Form {
            Group {
                Section("Apparence") {
                    Picker("Mode", selection: theme.$appearance) { ForEach(ThemeAppearance.allCases) { Text($0.label).tag($0) } }
                        .pickerStyle(.inline)
                        .labelsHidden()
                }
                Section {
                    Picker("Opacité du Liquid Glass", selection: theme.$opacity) { ForEach(GlassOpacity.allCases) { Text($0.label).tag($0) } }
                        .pickerStyle(.segmented)
                } header: {
                    Text("Opacité du Liquid Glass")
                } footer: {
                    Text("Les barres d'onglets et de titre suivent le réglage Liquid Glass d'iOS.")
                }
                Section("Palette") { ForEach(ThemePalette.allCases) { PaletteRow(palette: $0) } }
                Section {
                    // L'un ou l'autre : les deux décident de la couleur d'accent.
                    Toggle(isOn: Binding { theme.chameleon } set: { theme.chameleon = $0; if $0 { theme.wave = false } }) {
                        Label("Caméléon", systemImage: "eyedropper.halffull")
                    }
                    Toggle(isOn: Binding { theme.wave } set: { theme.wave = $0; if $0 { theme.chameleon = false } }) {
                        Label("RGB Wave", systemImage: "rainbow").symbolRenderingMode(.multicolor)
                    }
                } header: {
                    Text("Modes dynamiques")
                } footer: {
                    Text("Caméléon : le verre prend la couleur de vos LED allumées. RGB Wave : il fait défiler toutes les couleurs, sans suivre les LED ; il consomme un peu plus de batterie et se fige si « Réduire les animations » est activé.")
                }
                AppIconSection()
            }
            .themedRows()
        }
        .themedBackground()
        .safeAreaInset(edge: .top, spacing: 0) { AppPreview().padding(.horizontal).padding(.bottom, 8) }
        .navigationTitle("Apparence")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Miniature de Pilotage, faite des mêmes fonds et du même verre que l'app. Les tuiles s'allument au toucher.
private struct AppPreview: View {
    private struct Sample: Identifiable {
        var id: String { name }
        var name: String
        var icon: String
        var color: RGBColor
    }
    private static let samples = [
        Sample(name: "Barre bureau", icon: "lightbulb.led.wide.fill", color: RGBColor(r: 255, g: 60, b: 150)),
        Sample(name: "Ruban écran", icon: "light.strip.2.fill", color: RGBColor(r: 40, g: 190, b: 255)),
    ]
    @State private var lit: Set<String> = ["Barre bureau"]
    @Environment(\.liveColor) private var liveColor
    @AppStorage("theme.chameleon") private var chameleon = false

    var body: some View {
        // Aucune LED allumée : le Caméléon se montre avec la tuile allumée de l'aperçu.
        let sample = chameleon ? Self.samples.first { lit.contains($0.name) }?.color : nil
        VStack(spacing: 12) {
            GlassEffectContainer(spacing: 4) {
                HStack(spacing: 10) { ForEach(Self.samples) { tile($0) } }
            }
            PreviewBar()
        }
        .padding(14)
        .background { ThemeBackground() }
        .clipShape(.rect(cornerRadius: 28))
        .overlay { RoundedRectangle(cornerRadius: 28).strokeBorder(.primary.opacity(0.15)) }
        .environment(\.liveColor, liveColor ?? sample)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Aperçu de l'application")
    }

    private func tile(_ sample: Sample) -> some View {
        let isOn = lit.contains(sample.name)
        return Button { withAnimation(.smooth(duration: 0.25)) { lit.formSymmetricDifference([sample.name]) } } label: {
            HStack(spacing: 10) {
                Image(systemName: sample.icon).font(.callout)
                    .foregroundStyle(isOn ? (sample.color.luminance > 0.18 ? .black : .white) : .white.opacity(0.6))
                    .frame(width: 36, height: 36)
                    .background(isOn ? sample.color.color : .white.opacity(0.12), in: .circle)
                    .shadow(color: isOn ? sample.color.color : .clear, radius: 10)
                VStack(alignment: .leading, spacing: 1) {
                    Text(sample.name).font(.caption.weight(.semibold))
                    Text(isOn ? "80 %" : "Éteint").font(.caption2)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
            }
            .padding(10)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .tileGlass(isOn: isOn, cornerRadius: 20)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct PreviewBar: View {
    var theme = ThemeManager()

    var body: some View {
        HStack(spacing: 26) {
            Image(systemName: "lightbulb.led.fill").foregroundStyle(theme.accent)
            Image(systemName: "dot.radiowaves.left.and.right")
            Image(systemName: "gearshape.fill")
        }
        .font(.callout)
        .padding(.horizontal, 22)
        .frame(height: 38)
        .glassEffect(theme.chrome)
        .accessibilityHidden(true)
    }
}

private struct PaletteRow: View {
    let palette: ThemePalette
    var theme = ThemeManager()

    var body: some View {
        // Un mode dynamique remplace la palette ; en choisir une l'arrête.
        let selected = theme.palette == palette && !theme.chameleon && !theme.wave
        Button {
            theme.palette = palette
            theme.chameleon = false
            theme.wave = false
        } label: {
            HStack(spacing: 12) {
                HStack(spacing: -8) {
                    Circle().fill(palette.colors.0.color).frame(width: 26)
                    Circle().fill(palette.colors.1.color).frame(width: 26)
                }
                .accessibilityHidden(true)
                Text(palette.label).foregroundStyle(Color.primary)
                Spacer()
                if selected { Image(systemName: "checkmark").fontWeight(.semibold).accessibilityHidden(true) }
            }
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Noms des jeux d'icônes dans Assets.xcassets. Remplacer leur `icon.png` suffit à changer l'icône et sa vignette.
enum AppIcon: String, CaseIterable, Identifiable {
    case standard = "AppIcon-Default", neon = "AppIcon-Neon", glass = "AppIcon-Glass", studio = "AppIcon-Studio"
    var id: Self { self }
    var label: String {
        switch self {
        case .standard: "Classique"
        case .neon: "Néon"
        case .glass: "Verre"
        case .studio: "Studio"
        }
    }
    /// nil : icône principale.
    var alternateName: String? { self == .standard ? nil : rawValue }
    /// Lien vers le même PNG : iOS ne permet pas de lire une icône alternative par son nom.
    var image: UIImage? { UIImage(named: rawValue.replacing("AppIcon", with: "Preview")) }
}

private struct AppIconSection: View {
    @State private var current = UIApplication.shared.alternateIconName
    @State private var problem: String?

    var body: some View {
        Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 70))], spacing: 12) {
                ForEach(AppIcon.allCases) { icon in
                    let selected = current == icon.alternateName
                    Button { choose(icon) } label: {
                        VStack(spacing: 6) {
                            Image(uiImage: icon.image ?? UIImage()).resizable().frame(width: 60, height: 60)
                                .clipShape(.rect(cornerRadius: 14))
                                .padding(4)
                                .overlay { if selected { RoundedRectangle(cornerRadius: 18).strokeBorder(.tint, lineWidth: 3) } }
                            Text(icon.label).font(.caption).fontWeight(selected ? .semibold : .regular)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Icône \(icon.label)")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.vertical, 4)
            if let problem { Text(problem).font(.footnote).foregroundStyle(.red) }
        } header: {
            Text("Icône de l'application")
        }
    }

    private func choose(_ icon: AppIcon) {
        guard icon.alternateName != current else { return }
        Task {
            do {
                try await UIApplication.shared.setAlternateIconName(icon.alternateName)
                problem = nil
            } catch { problem = "Icône inchangée : \(error.localizedDescription)" }
            current = UIApplication.shared.alternateIconName
        }
    }
}
