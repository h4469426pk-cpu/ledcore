import SwiftUI

/// Canaux de 0 à 255, comme dans le cœur.
nonisolated struct RGBColor: Codable, Hashable, Sendable {
    var r: Double
    var g: Double
    var b: Double

    static let white = RGBColor(r: 255, g: 255, b: 255)
    static let black = RGBColor(r: 0, g: 0, b: 0)

    var color: Color { Color(.sRGB, red: r / 255, green: g / 255, blue: b / 255) }
    var rounded: RGBColor { RGBColor(r: r.rounded(), g: g.rounded(), b: b.rounded()) }
    var hex: String { String(format: "#%02X%02X%02X", Int(r.rounded()), Int(g.rounded()), Int(b.rounded())) }

    func mixed(with other: RGBColor, _ amount: Double) -> RGBColor {
        RGBColor(r: r + (other.r - r) * amount, g: g + (other.g - g) * amount, b: b + (other.b - b) * amount)
    }

    /// Luminance relative WCAG, de 0 à 1.
    var luminance: Double {
        func linear(_ value: Double) -> Double {
            let v = value / 255
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    /// Même teinte, éclaircie ou assombrie jusqu'à rester lisible (4,5:1) sur un fond noir ou blanc.
    func readable(onDark dark: Bool) -> RGBColor {
        var result = self
        while dark ? result.luminance < 0.2 : result.luminance > 0.17 {
            result = result.mixed(with: dark ? .white : .black, 0.08)
        }
        return result
    }

    /// Aperçu à l'écran seulement : la teinte envoyée est calculée par le pilote.
    static func white(kelvin: Double) -> RGBColor {
        let warm = RGBColor(r: 255, g: 137, b: 14), neutral = RGBColor(r: 255, g: 236, b: 214), cold = RGBColor(r: 195, g: 225, b: 255)
        return kelvin < 4800
            ? warm.mixed(with: neutral, max(0, (kelvin - 1800) / 3000))
            : neutral.mixed(with: cold, min(1, (kelvin - 4800) / 2200))
    }
}
