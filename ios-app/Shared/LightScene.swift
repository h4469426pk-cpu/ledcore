import Foundation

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
