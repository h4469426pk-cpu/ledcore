import Foundation

/// JSON libre : l'état et les commandes appartiennent au cœur JS. L'app les transporte sans les figer,
/// un bundle rechargé peut donc ajouter des champs sans recompiler l'app.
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
    var number: Double? { if case .number(let v) = self { v } else { nil } }
    var string: String? { if case .string(let v) = self { v } else { nil } }
    var bool: Bool? { if case .bool(let v) = self { v } else { nil } }
}

nonisolated extension JSONValue: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral,
    ExpressibleByDictionaryLiteral, ExpressibleByArrayLiteral {
    init(stringLiteral value: String) { self = .string(value) }
    init(integerLiteral value: Int) { self = .number(Double(value)) }
    init(booleanLiteral value: Bool) { self = .bool(value) }
    init(dictionaryLiteral elements: (String, JSONValue)...) { self = .object(Dictionary(elements) { $1 }) }
    init(arrayLiteral elements: JSONValue...) { self = .array(elements) }
}

nonisolated struct DriverInfo: Codable, Equatable, Identifiable, Sendable {
    struct GATT: Codable, Equatable, Sendable {
        var write: String
        var notify: String
        var writeType: String
        var minIntervalMs: Int
    }
    struct Effect: Codable, Equatable, Sendable {
        var id: Int
        var name: String
    }
    var id: String
    var name: String
    var gatt: GATT
    var commands: [String]
    var unverifiedCommands: [String]
    var effects: [Effect]
    var effectIdRange: [Int]
}

/// Une écriture BLE décidée par le cœur. Voir `Write` dans local-core-server/src/core/types.ts.
nonisolated struct CoreWrite: Codable, Equatable, Sendable {
    var bytes: [UInt8]
    var delayAfterMs: Int = 0
    var coalesce: String?
    var verified: Bool = true
}

nonisolated struct Encoded: Codable, Sendable {
    var state: JSONValue
    var writes: [CoreWrite]
}

nonisolated struct DriverMatch: Codable, Equatable, Sendable {
    var driverId: String
    var confidence: String
    var mac: String?
    var productId: Int?
}

nonisolated struct CoreManifest: Codable, Equatable, Sendable {
    var sha256: String
    var size: Int
    var builtAt: Int
    var apiVersion: Int
    var signature: String
}

nonisolated extension Sequence<UInt8> {
    var hex: String { map { String(format: "%02x", $0) }.joined(separator: " ") }
}
