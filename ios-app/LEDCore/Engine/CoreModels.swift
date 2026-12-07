import Foundation

/// JSON libre : l'état et les commandes appartiennent aux pilotes JS. L'app les transporte sans les figer,
/// un pilote modifié peut donc ajouter des champs sans recompiler l'app.
nonisolated enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }

    subscript(key: String) -> JSONValue? {
        if case .object(let fields) = self { fields[key] } else { nil }
    }
    func setting(_ key: String, _ value: JSONValue) -> JSONValue {
        guard case .object(var fields) = self else { return self }
        fields[key] = value
        return .object(fields)
    }
    var number: Double? { if case .number(let v) = self { v } else { nil } }
    var string: String? { if case .string(let v) = self { v } else { nil } }
    var bool: Bool? { if case .bool(let v) = self { v } else { nil } }
    func decoded<Value: Decodable>(_ type: Value.Type = Value.self) -> Value? {
        (try? JSONEncoder().encode(self)).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }
}

nonisolated extension JSONValue: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral,
    ExpressibleByDictionaryLiteral, ExpressibleByArrayLiteral {
    init(stringLiteral value: String) { self = .string(value) }
    init(integerLiteral value: Int) { self = .number(Double(value)) }
    init(booleanLiteral value: Bool) { self = .bool(value) }
    init(dictionaryLiteral elements: (String, JSONValue)...) { self = .object(Dictionary(elements) { $1 }) }
    init(arrayLiteral elements: JSONValue...) { self = .array(elements) }
}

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

nonisolated extension Sequence<UInt8> {
    var hex: String { map { String(format: "%02x", $0) }.joined(separator: " ") }
}

nonisolated extension [UInt8] {
    /// Mêmes écritures acceptées que `parseHex` du cœur : « 7e0704 », « 7e 07 04 », « 0x7e, 0x07 ».
    init?(hex text: String) {
        let digits = text.replacing("0x", with: "").replacing("0X", with: "").filter { !$0.isWhitespace && !":,-".contains($0) }
        guard !digits.isEmpty, digits.count.isMultiple(of: 2), digits.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        self = stride(from: 0, to: digits.count, by: 2).map {
            let start = digits.index(digits.startIndex, offsetBy: $0)
            return UInt8(digits[start...digits.index(after: start)], radix: 16)!
        }
    }
}
