import Foundation

// Formules de trames du Laboratoire. Ici, des données seulement : le calcul est dans led-drivers/src/formulas.ts.

nonisolated struct ChecksumSettings: Codable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case none, sum, xor, crc8, custom
        var id: Self { self }
        var label: String {
            switch self {
            case .none: "Aucun"
            case .sum: "Somme 8 bits"
            case .xor: "XOR"
            case .crc8: "CRC-8"
            case .custom: "JS personnalisé"
            }
        }
    }
    var kind = Kind.none
    /// Premier octet couvert.
    var from = 0
    /// Octet remplacé ; nil = ajouté à la fin.
    var at: Int?
    var poly: UInt8 = 0x07
    var initial: UInt8 = 0
    var xorOut: UInt8 = 0
    var reflected = false
    var source = "return bytes.reduce((a, b) => a + b, 0)"

    var json: JSONValue {
        var algorithm: [String: JSONValue] = ["kind": .string(kind.rawValue)]
        if kind == .crc8 {
            algorithm["poly"] = .number(Double(poly))
            algorithm["init"] = .number(Double(initial))
            algorithm["xorOut"] = .number(Double(xorOut))
            algorithm["reflected"] = .bool(reflected)
        }
        if kind == .custom { algorithm["source"] = .string(source) }
        var config: [String: JSONValue] = ["algorithm": .object(algorithm), "from": .number(Double(from))]
        if let at { config["at"] = .number(Double(at)) }
        return .object(config)
    }
}

/// Un bloc du constructeur, donc un octet de la trame.
nonisolated enum FrameToken: Codable, Hashable, Sendable {
    enum Variable: String, CaseIterable, Sendable {
        case r, g, b, brightness, brightness255, speed, speed255, effect, seq
        var label: String {
            switch self {
            case .r: "Rouge"
            case .g: "Vert"
            case .b: "Bleu"
            case .brightness: "Luminosité 0-100"
            case .brightness255: "Luminosité 0-255"
            case .speed: "Vitesse 0-100"
            case .speed255: "Vitesse 0-255"
            case .effect: "Numéro d'effet"
            case .seq: "Compteur de séquence"
            }
        }
        var short: String {
            switch self {
            case .r, .g, .b: rawValue.uppercased()
            case .brightness: "Lum %"
            case .brightness255: "Lum 255"
            case .speed: "Vit %"
            case .speed255: "Vit 255"
            case .effect: "Effet"
            case .seq: "Séq"
            }
        }
    }
    case byte(UInt8)
    case variable(Variable)
    /// Couvre les blocs qui le précèdent, à partir de `from`. `at` ne sert pas.
    case checksum(ChecksumSettings)

    init(from decoder: any Decoder) throws {
        let json = try JSONValue(from: decoder)
        if let number = json.number, let byte = UInt8(exactly: number) { self = .byte(byte) }
        else if let name = json.string, let variable = Variable(rawValue: name) { self = .variable(variable) }
        else if let checksum = ChecksumSettings(json) { self = .checksum(checksum) }
        else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bloc inconnu")) }
    }
    func encode(to encoder: any Encoder) throws { try json.encode(to: encoder) }

    var json: JSONValue {
        switch self {
        case .byte(let byte): .number(Double(byte))
        case .variable(let variable): .string(variable.rawValue)
        case .checksum(let settings): settings.json
        }
    }
    var short: String {
        switch self {
        case .byte(let byte): String(format: "%02X", byte)
        case .variable(let variable): variable.short
        case .checksum: "Σ"
        }
    }
}

nonisolated extension ChecksumSettings {
    init?(_ json: JSONValue) {
        guard let algorithm = json["algorithm"], let kind = algorithm["kind"]?.string.flatMap(Kind.init), kind != .none else { return nil }
        func byte(_ key: String, _ fallback: UInt8) -> UInt8 { algorithm[key]?.number.flatMap(UInt8.init(exactly:)) ?? fallback }
        self.init(
            kind: kind, from: json["from"]?.number.flatMap(Int.init(exactly:)) ?? 0, poly: byte("poly", 0x07), initial: byte("init", 0),
            xorOut: byte("xorOut", 0), reflected: algorithm["reflected"]?.bool ?? false, source: algorithm["source"]?.string ?? Self().source
        )
    }
}

nonisolated extension [FrameToken] {
    /// Trame déjà scellée : l'octet du checksum redevient un bloc, pour être recalculé.
    init(_ bytes: [UInt8], checksum: ChecksumSettings) {
        self = bytes.map(FrameToken.byte)
        guard checksum.kind != .none, !isEmpty else { return }
        let at = Swift.min(checksum.at ?? count - 1, count - 1)
        var settings = checksum
        settings.at = nil
        self[at] = .checksum(settings)
    }
    var text: String { map(\.short).joined(separator: " ") }
    func uses(_ variables: FrameToken.Variable...) -> Bool { variables.contains { contains(.variable($0)) } }
}

/// Fonctions d'un pilote qu'une formule peut fournir ou remplacer.
nonisolated enum DriverFunction: String, CaseIterable, Identifiable, Sendable {
    case powerOn, powerOff, color, brightness, effect
    var id: Self { self }
    var label: String {
        switch self {
        case .powerOn: "setPower · ON"
        case .powerOff: "setPower · OFF"
        case .color: "setColor"
        case .brightness: "setBrightness"
        case .effect: "setEffect"
        }
    }
    /// Sans ces blocs, la fonction enverrait toujours la même chose.
    func missing(in tokens: [FrameToken]) -> String? {
        switch self {
        case .powerOn, .powerOff: nil
        case .color: [FrameToken.Variable.r, .g, .b].allSatisfy { tokens.uses($0) } ? nil : "Il faut les blocs R, G et B."
        case .brightness: tokens.uses(.brightness, .brightness255) ? nil : "Il faut un bloc Luminosité."
        case .effect: tokens.uses(.effect) ? nil : "Il faut un bloc Numéro d'effet."
        }
    }
}

/// Voir `Formulas` dans led-drivers/src/formulas.ts.
nonisolated struct DriverFormulas: Codable, Equatable, Sendable {
    var setPowerOn: [FrameToken]?
    var setPowerOff: [FrameToken]?
    var setColor: [FrameToken]?
    var setBrightness: [FrameToken]?
    var setEffect: [FrameToken]?
    var effects: [DriverInfo.Effect]?

    private static func path(_ function: DriverFunction) -> WritableKeyPath<Self, [FrameToken]?> {
        switch function {
        case .powerOn: \.setPowerOn
        case .powerOff: \.setPowerOff
        case .color: \.setColor
        case .brightness: \.setBrightness
        case .effect: \.setEffect
        }
    }
    subscript(function: DriverFunction) -> [FrameToken]? {
        get { self[keyPath: Self.path(function)] }
        set { self[keyPath: Self.path(function)] = newValue }
    }
    var functions: [DriverFunction] { DriverFunction.allCases.filter { self[$0] != nil } }
}

nonisolated enum FrameDiff {
    /// Positions où les trames diffèrent. Un octet absent de l'une d'elles compte comme différent.
    static func changes(_ frames: [[UInt8]]) -> Set<Int> {
        guard frames.count > 1 else { return [] }
        return Set((0..<(frames.map(\.count).max() ?? 0)).filter { index in
            Set(frames.map { $0.indices.contains(index) ? Int($0[index]) : -1 }).count > 1
        })
    }
}
