import Foundation

/// Un pilote en service : les réglages de sa fiche et ce que son code déclare savoir faire.
nonisolated struct DriverInfo: Equatable, Identifiable, Sendable {
    struct Effect: Codable, Equatable, Sendable {
        var id: Int
        var name: String
    }
    struct Schedules: Codable, Equatable, Sendable {
        var slots: Int
        var actions: [String]
        var readable: Bool
        var once: Bool
    }
    struct Features: Codable, Equatable, Sendable {
        var commands: [String]
        var unverifiedCommands: [String]
        var effects: [Effect]
        var effectIdRange: [Int]
        var schedules: Schedules?
        /// Le code a sa propre fonction `match`.
        var matches: Bool
    }
    var id: String
    var name: String
    var icon: String
    var gatt: DriverFile.BLE
    var commands: [String]
    var unverifiedCommands: [String]
    var effects: [Effect]
    var effectIdRange: [Int]
    /// nil : pas d'horaires.
    var schedules: Schedules?
    var matches: Bool

    init(_ file: DriverFile, _ features: Features) {
        id = file.id
        name = file.name
        icon = file.icon
        gatt = file.ble
        commands = features.commands
        unverifiedCommands = features.unverifiedCommands
        effects = features.effects
        effectIdRange = features.effectIdRange
        schedules = features.schedules
        matches = features.matches
    }
}

/// Trames produites par une commande pendant l'essai d'un pilote.
nonisolated struct DriverCheck: Codable, Equatable, Sendable {
    var command: String
    var frames: [String]
}

/// Une écriture BLE décidée par le cœur. Voir `Write` dans led-drivers/src/types.ts.
nonisolated struct CoreWrite: Codable, Equatable, Sendable {
    var bytes: [UInt8]
    var delayAfterMs: Int = 0
    var coalesce: String?
    var verified: Bool = true
    /// Laboratoire : autre canal que celui du pilote.
    var characteristic: String?
    var withResponse: Bool?
}

nonisolated struct Encoded: Codable, Sendable {
    var state: JSONValue
    var writes: [CoreWrite]
}

/// Effet calculé par le cœur et envoyé comme une suite de couleurs. Voir software-effects.ts.
nonisolated struct SoftwareEffect: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var usesColor: Bool
    var slowestMs: Double
    var fastestMs: Double

    func period(speed: Double) -> Double { slowestMs * pow(fastestMs / slowestMs, (speed - 1) / 99) / 1000 }
}

nonisolated struct FuzzStep: Codable, Equatable, Sendable {
    var kind: String
    var bytes: [UInt8]
    var delayAfterMs: Int
    var index: Int?
    var value: Int?
    var index2: Int?
    var value2: Int?
}

nonisolated struct DriverMatch: Codable, Equatable, Sendable {
    var driverId: String
    var confidence: String
    var mac: String?
    var productId: Int?
}
