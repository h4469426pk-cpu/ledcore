import AppIntents
import Foundation

// Compilé dans l'app et dans les widgets. Identifiants enregistrés dans les raccourcis : ne pas en changer le format.

struct LEDDeviceEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Appareil LED"
    static let defaultQuery = LEDDeviceQuery()

    /// Identifiant Bluetooth attribué par cet iPhone.
    var id: UUID
    @Property(title: "Nom") var name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)", image: .init(systemName: "lightbulb.led.fill")) }

    init(id: UUID, name: String) {
        self.id = id
        self.name = name
    }
}

struct LEDDeviceQuery: EntityStringQuery {
    @MainActor private var all: [LEDDeviceEntity] {
        #if WIDGETS
        SharedLights.load().lights.filter { $0.members == nil }.map { LEDDeviceEntity(id: $0.id, name: $0.name) }
        #else
        AppModel.current.devices.devices.map(LEDDeviceEntity.init)
        #endif
    }
    @MainActor func suggestedEntities() async throws -> [LEDDeviceEntity] { all }
    @MainActor func entities(for identifiers: [UUID]) async throws -> [LEDDeviceEntity] { all.filter { identifiers.contains($0.id) } }
    @MainActor func entities(matching string: String) async throws -> [LEDDeviceEntity] { all.filter { $0.name.localizedStandardContains(string) } }
}

/// Couleur nommée, blanc, ou code hexadécimal saisi dans la recherche.
struct LEDColorEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Couleur LED"
    static let defaultQuery = LEDColorQuery()

    /// « FF8800 » ou « white-2000 ».
    var id: String
    @Property(title: "Nom") var name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    private init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    static let presets = [
        ("FF0000", "Rouge"), ("FF6E00", "Orange"), ("FFDC00", "Jaune"), ("00FF00", "Vert"), ("00DCFF", "Cyan"), ("0000FF", "Bleu"),
        ("8C00FF", "Violet"), ("FF00C8", "Rose"), ("white-2000", "Blanc chaud"), ("white-4000", "Blanc neutre"), ("white-7000", "Blanc froid"),
    ].map { LEDColorEntity(id: $0, name: $1) }

    /// nil si ce n'est ni une couleur connue ni un code de 6 chiffres hexadécimaux.
    init?(code: String) {
        let trimmed = code.trimmingCharacters(in: .whitespaces)
        if let preset = Self.presets.first(where: { $0.id.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            self = preset
            return
        }
        let digits = (trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed).uppercased()
        guard digits.count == 6, [UInt8](hex: digits)?.count == 3 else { return nil }
        self = Self.presets.first { $0.id == digits } ?? LEDColorEntity(id: digits, name: "#\(digits)")
    }

    /// Teinte à l'écran.
    var preview: RGBColor {
        let command = command
        if let kelvin = command["kelvin"]?.number { return .white(kelvin: kelvin) }
        return RGBColor(r: command["r"]?.number ?? 0, g: command["g"]?.number ?? 0, b: command["b"]?.number ?? 0)
    }

    var command: JSONValue {
        if id.hasPrefix("white-"), let kelvin = Int(id.dropFirst(6)) { return ["type": "white", "kelvin": .number(Double(kelvin))] }
        let bytes = ([UInt8](hex: id) ?? []).map { JSONValue.number(Double($0)) }
        return bytes.count == 3 ? ["type": "color", "r": bytes[0], "g": bytes[1], "b": bytes[2]] : .null
    }
}

struct LEDColorQuery: EntityStringQuery {
    func suggestedEntities() async throws -> [LEDColorEntity] { LEDColorEntity.presets }
    func entities(for identifiers: [String]) async throws -> [LEDColorEntity] { identifiers.compactMap(LEDColorEntity.init(code:)) }
    func entities(matching string: String) async throws -> [LEDColorEntity] {
        LEDColorEntity(code: string).map { [$0] } ?? LEDColorEntity.presets.filter { $0.name.localizedStandardContains(string) }
    }
}

/// Scène fournie ou enregistrée, ou effet joué par l'appareil lui-même.
struct LEDSceneEntity: AppEntity {
    enum Content: Sendable {
        case scene(LightScene)
        case effect(driverID: String, command: JSONValue)
    }
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Scène ou effet LED"
    static let defaultQuery = LEDSceneQuery()

    /// « scene:UUID », « effect:pilote:numéro » ou « effect:pilote:candle ».
    var id: String
    @Property(title: "Nom") var name: String
    var detail: String
    var symbol: String
    var content: Content
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(detail)", image: .init(systemName: symbol))
    }

    init(id: String, name: String, detail: String = "", symbol: String = "sparkles", content: Content) {
        self.id = id
        self.detail = detail
        self.symbol = symbol
        self.content = content
        self.name = name
    }

    init(_ scene: LightScene) {
        self.init(id: "scene:\(scene.id.uuidString)", name: scene.name, detail: "Scène", symbol: scene.symbol, content: .scene(scene))
    }
}

#if WIDGETS
/// L'app retrouve la scène par son identifiant ; l'extension n'a qu'à le transmettre.
struct LEDSceneQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [LEDSceneEntity] {
        identifiers.map { LEDSceneEntity(id: $0, name: "", content: .effect(driverID: "", command: .null)) }
    }
}
#endif
