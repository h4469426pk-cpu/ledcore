import Foundation

// Échangés entre l'iPhone et la montre, en JSON. Les deux apps sont installées ensemble.

/// Tout ce que la montre doit connaître. L'iPhone fait foi : le dernier envoi remplace les autres.
nonisolated struct WatchConfig: Codable, Equatable, Sendable {
    var devices: [SavedDevice] = []
    var groups: [LightGroup] = []
    var tiles: [HomeLayout.Tile] = []
    var scenes: [LightScene] = []
    var favorites: [RGBColor] = []
    /// Pilotes personnels ou modifiés. Les autres sont déjà dans l'app de la montre.
    var drivers: [DriverFile] = []
    /// Réglages `theme.*`.
    var theme: [String: String] = [:]
    /// Date des derniers états reçus de la montre, voir `WatchStates`.
    var acknowledged = 0.0
    /// Date d'envoi : un fichier en retard ne remplace pas une configuration plus récente.
    var date = 0.0
}

/// Ordre donné sur la montre, exécuté par l'iPhone. Valeurs absolues : le refaire ne change rien.
nonisolated struct WatchRequest: Codable, Equatable, Sendable {
    struct Order: Codable, Equatable, Sendable {
        var device: UUID
        var commands: [JSONValue]
    }
    /// Au-delà, la montre a déjà agi sans l'iPhone.
    static let lifetime = 8.0

    var date = Date.now.timeIntervalSince1970
    var orders: [Order] = []
    /// Scène animée à lancer après les ordres, sur les mêmes appareils.
    var animation: LightScene?

    var isExpired: Bool { abs(Date.now.timeIntervalSince1970 - date) > Self.lifetime }
}

nonisolated struct WatchReply: Codable, Equatable, Sendable {
    /// Appareils qui n'ont pas obéi, avec la raison.
    var failures: [UUID: String] = [:]
    var states: [UUID: JSONValue] = [:]
    /// L'animation demandée tourne.
    var isAnimating = false
}

/// États des appareils que la montre a pilotés sans l'iPhone.
nonisolated struct WatchStates: Codable, Equatable, Sendable {
    var date: Double
    var states: [UUID: JSONValue]
}

nonisolated extension WatchConfig {
    static let themeKeys = ["theme.appearance", "theme.glass", "theme.palette", "theme.chameleon", "theme.wave"]
}
