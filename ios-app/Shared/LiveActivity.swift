import ActivityKit
import Foundation

/// Tout est dans `ContentState` : les vues n'ont ni le thème ni les réglages de l'app.
nonisolated struct LEDControlAttributes: ActivityAttributes {
    /// 4 Ko au plus, limite d'ActivityKit.
    struct ContentState: Codable, Hashable, Sendable {
        struct Item: Codable, Hashable, Identifiable, Sendable {
            var id: UUID
            var name: String
            var icon: String
            var isOn: Bool
            /// nil : éteint, ou couleurs décidées par l'appareil.
            var color: RGBColor?
            var brightness: Int
            /// Scène, effet ou état.
            var detail: String
            /// Positions dans `devices`.
            var members: [Int]
        }
        struct Swatch: Codable, Hashable, Identifiable, Sendable {
            /// Identifiant de `LEDColorEntity` ou de `LEDSceneEntity`.
            var id: String
            var name: String
            var color: RGBColor
            /// nil : simple couleur.
            var symbol: String?
        }
        struct Look: Codable, Hashable, Sendable {
            var style = LiveActivitySettings.Style.flat
            var density = LiveActivitySettings.Density.standard
            var island = LiveActivitySettings.Island.full
            /// Thème de l'app. nil : suit l'iPhone.
            var background: RGBColor?
            var isDark: Bool?
            var accent: RGBColor?
            var keyline: RGBColor?
        }

        var devices: [UUID] = []
        /// nil : aucun appareil enregistré.
        var main: Item?
        var slots: [Item] = []
        var swatches: [Swatch] = []
        var look = Look()
    }
}

nonisolated extension Int {
    /// Luminosité au palier suivant, sans jamais éteindre.
    func stepped(_ step: Int) -> Int { step < 0 ? Swift.max(1, self + step) : self < step ? step : Swift.min(100, self + step) }
}

nonisolated struct LiveActivitySettings: Codable, Equatable, Sendable {
    enum Style: String, Codable, CaseIterable, Identifiable, Sendable {
        case flat, glass, oled, theme
        var id: Self { self }
        var label: String {
            switch self {
            case .flat: "Ultra-Simple / Plat"
            case .glass: "Liquid Glass Translucide"
            case .oled: "Noir Absolu OLED"
            case .theme: "Thème de l'app"
            }
        }
    }
    enum Density: String, Codable, CaseIterable, Identifiable, Sendable {
        case compact, standard, full
        var id: Self { self }
        var label: String {
            switch self {
            case .compact: "Compacte"
            case .standard: "Standard"
            case .full: "Complète"
            }
        }
    }
    enum Island: String, Codable, CaseIterable, Identifiable, Sendable {
        case full, dot, hidden
        var id: Self { self }
        var label: String {
            switch self {
            case .full: "Complète"
            case .dot: "Minimale"
            case .hidden: "Invisible"
            }
        }
    }
    enum Tint: String, Codable, CaseIterable, Identifiable, Sendable {
        case neutral, lights, theme
        var id: Self { self }
        var label: String {
            switch self {
            case .neutral: "Neutre"
            case .lights: "Couleur des LED"
            case .theme: "Palette du thème"
            }
        }
    }
    static let slotCount = 4

    var isEnabled = false
    /// S'affiche quand une LED s'allume, se ferme quand toutes sont éteintes.
    var isAutomatic = true
    /// Minutes sur l'écran verrouillé après l'extinction.
    var closeDelay = 0
    /// nil : première tuile de Pilotage.
    var main: UUID?
    /// nil : les premières tuiles de Pilotage.
    var slots: [UUID]?
    /// nil : couleurs favorites, complétées par quelques couleurs courantes.
    var swatches: [String]?
    var style = Style.flat
    var density = Density.standard
    var island = Island.full
    var tint = Tint.neutral
}
