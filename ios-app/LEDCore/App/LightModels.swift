import SwiftUI

nonisolated extension RGBColor {
    var json: JSONValue { ["r": .number(r), "g": .number(g), "b": .number(b)] }

    var name: String {
        let hsv = HSVColor(self), hue = hsv.h * 360
        if hsv.v == 0 { return "Noir" }
        if hsv.s < 0.15 { return "Blanc" }
        let names: [(Double, String)] = [(15, "Rouge"), (42, "Orange"), (70, "Jaune"), (165, "Vert"), (200, "Cyan"), (255, "Bleu"), (290, "Violet"), (345, "Rose")]
        return names.first { hue < $0.0 }?.1 ?? "Rouge"
    }
}

/// Teinte, saturation et valeur, de 0 à 1.
nonisolated struct HSVColor: Equatable, Sendable {
    var h: Double
    var s: Double
    var v: Double

    var rgb: RGBColor {
        func channel(_ offset: Double) -> Double {
            let k = (offset + h * 6).truncatingRemainder(dividingBy: 6)
            return 255 * (v - v * s * max(0, min(k, 4 - k, 1)))
        }
        return RGBColor(r: channel(5), g: channel(3), b: channel(1)).rounded
    }
}

nonisolated extension HSVColor {
    init(_ rgb: RGBColor) {
        let top = max(rgb.r, rgb.g, rgb.b), delta = top - min(rgb.r, rgb.g, rgb.b)
        let turn: Double = if delta == 0 { 0 }
            else if top == rgb.r { (rgb.g - rgb.b) / delta }
            else if top == rgb.g { 2 + (rgb.b - rgb.r) / delta }
            else { 4 + (rgb.r - rgb.g) / delta }
        self.init(h: (turn < 0 ? turn + 6 : turn) / 6, s: top == 0 ? 0 : delta / top, v: top / 255)
    }
}

/// Lecture de l'état tenu par le cœur, pour l'affichage.
nonisolated struct LightState: Equatable, Sendable {
    enum Look: Equatable { case color, white(kelvin: Double), effect(id: Int, speed: Double), candle(speed: Double) }

    /// nil : inconnu tant que l'appareil n'a pas répondu ou reçu d'ordre.
    var power: Bool?
    /// À afficher : le dernier état connu si l'appareil ne sait pas dire le sien.
    var isOn: Bool
    var brightness: Double
    var rgb: RGBColor
    var look: Look

    init(_ state: JSONValue?) {
        power = state?["power"]?.bool
        isOn = power ?? state?["lastPower"]?.bool ?? false
        brightness = state?["brightness"]?.number ?? 100
        let channel = { (key: String) in state?["rgb"]?[key]?.number ?? 255 }
        rgb = RGBColor(r: channel("r"), g: channel("g"), b: channel("b"))
        let details = state?["look"], speed = details?["speed"]?.number ?? 50
        look = switch details?["kind"]?.string {
        case "white": .white(kelvin: details?["kelvin"]?.number ?? 4000)
        case "effect": .effect(id: Int(details?["id"]?.number ?? 0), speed: speed)
        case "candle": .candle(speed: speed)
        default: .color
        }
    }

    /// nil : éteint, ou couleurs décidées par l'appareil (effet matériel).
    var displayed: RGBColor? {
        guard power != false else { return nil }
        return switch look {
        case .color, .candle: rgb
        case .white(let kelvin): .white(kelvin: kelvin)
        case .effect: nil
        }
    }

    /// Commandes qui remettent un appareil dans cet état.
    var commands: [JSONValue] {
        if power == false { return [["type": "power", "on": false]] }
        let color: JSONValue = ["type": "color", "r": .number(rgb.r), "g": .number(rgb.g), "b": .number(rgb.b)]
        let looks: [JSONValue] = switch look {
        case .color: [color]
        case .white(let kelvin): [["type": "white", "kelvin": .number(kelvin)]]
        case .effect(let id, let speed): [["type": "effect", "id": .number(Double(id)), "speed": .number(speed)]]
        case .candle(let speed): [color, ["type": "candle", "speed": .number(speed)]]
        }
        return [["type": "power", "on": true], ["type": "brightness", "value": .number(brightness)]] + looks
    }
}

/// Réglage complet, rappelé d'un geste.
nonisolated struct LightScene: Codable, Equatable, Identifiable, Sendable {
    struct Animation: Codable, Equatable, Sendable {
        var id: String
        var speed: Double
    }
    var id: UUID
    var name: String
    var symbol: String
    /// Scène enregistrée : commandes propres à chaque appareil.
    var devices: [UUID: [JSONValue]] = [:]
    /// Scène fournie : réparties à tour de rôle entre les appareils.
    var cycle: [[JSONValue]] = []
    var animation: Animation?

    /// Identifiants fixes : les raccourcis iOS s'y référeront.
    static let presets: [LightScene] = {
        func id(_ n: Int) -> UUID { UUID(uuidString: "1EDC0DE0-0000-4000-8000-00000000000\(n)")! }
        func white(_ kelvin: Int, _ level: Int) -> [JSONValue] {
            [["type": "power", "on": true], ["type": "brightness", "value": .number(Double(level))],
             ["type": "white", "kelvin": .number(Double(kelvin))]]
        }
        func color(_ r: Int, _ g: Int, _ b: Int, _ level: Int) -> [JSONValue] {
            [["type": "power", "on": true], ["type": "brightness", "value": .number(Double(level))],
             ["type": "color", "r": .number(Double(r)), "g": .number(Double(g)), "b": .number(Double(b))]]
        }
        return [
            LightScene(id: id(1), name: "Lecture", symbol: "book.fill", cycle: [white(4500, 90)]),
            LightScene(id: id(2), name: "Cinéma", symbol: "popcorn.fill", cycle: [white(2000, 15)]),
            LightScene(id: id(3), name: "Cyber", symbol: "gamecontroller.fill", cycle: [color(255, 0, 160, 100), color(0, 200, 255, 100)]),
            LightScene(id: id(4), name: "Vague", symbol: "water.waves", cycle: [color(0, 120, 255, 100)], animation: .init(id: "wave", speed: 45)),
            LightScene(id: id(5), name: "Nuit", symbol: "moon.fill", cycle: [white(1800, 3)]),
        ]
    }()
}
