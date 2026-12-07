import AppIntents
import Foundation

// Les identifiants ci-dessous sont enregistrés dans les raccourcis : ne pas en changer le format.

struct LEDDeviceEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Appareil LED"
    static let defaultQuery = LEDDeviceQuery()

    /// Identifiant Bluetooth attribué par cet iPhone.
    var id: UUID
    @Property(title: "Nom") var name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)", image: .init(systemName: "lightbulb.led.fill")) }

    init(_ device: SavedDevice) {
        id = device.id
        name = device.name
    }
}

struct LEDDeviceQuery: EntityStringQuery {
    @MainActor func suggestedEntities() async throws -> [LEDDeviceEntity] { AppModel.current.devices.devices.map(LEDDeviceEntity.init) }
    @MainActor func entities(for identifiers: [UUID]) async throws -> [LEDDeviceEntity] {
        AppModel.current.devices.devices.filter { identifiers.contains($0.id) }.map(LEDDeviceEntity.init)
    }
    @MainActor func entities(matching string: String) async throws -> [LEDDeviceEntity] {
        AppModel.current.devices.devices.filter { $0.name.localizedStandardContains(string) }.map(LEDDeviceEntity.init)
    }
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

    init(_ scene: LightScene) {
        id = "scene:\(scene.id.uuidString)"
        detail = "Scène"
        symbol = scene.symbol
        content = .scene(scene)
        name = scene.name
    }

    init(_ driver: DriverInfo, effect: Int) {
        id = "effect:\(driver.id):\(effect)"
        detail = driver.name
        symbol = "sparkles"
        content = .effect(driverID: driver.id, command: ["type": "effect", "id": .number(Double(effect))])
        name = driver.effects.first { $0.id == effect }?.name ?? "Effet n° \(effect)"
    }

    init(candle driver: DriverInfo) {
        id = "effect:\(driver.id):candle"
        detail = driver.name
        symbol = "flame.fill"
        content = .effect(driverID: driver.id, command: ["type": "candle"])
        name = "Bougie"
    }
}

struct LEDSceneQuery: EntityStringQuery {
    /// Seuls les pilotes des appareils enregistrés comptent.
    @MainActor private var drivers: [DriverInfo] {
        let model = AppModel.current, used = Set(model.devices.devices.map(\.driverID))
        return model.engine.drivers.filter { used.contains($0.id) && $0.commands.contains("effect") }
    }

    @MainActor func suggestedEntities() async throws -> [LEDSceneEntity] {
        (AppModel.current.lighting.scenes + LightScene.presets).map(LEDSceneEntity.init) + drivers.flatMap { driver in
            (driver.commands.contains("candle") ? [LEDSceneEntity(candle: driver)] : [])
                + driver.effects.map { LEDSceneEntity(driver, effect: $0.id) }
        }
    }

    @MainActor func entities(for identifiers: [String]) async throws -> [LEDSceneEntity] {
        let known = Dictionary(try await suggestedEntities().map { ($0.id, $0) }) { first, _ in first }
        return identifiers.compactMap { id in
            if let entity = known[id] { return entity }
            // Effet sans nom, désigné par son numéro.
            let parts = id.split(separator: ":")
            guard parts.count == 3, parts[0] == "effect", let number = Int(parts[2]) else { return nil }
            return numbered(number).first { $0.id == id }
        }
    }

    @MainActor func entities(matching string: String) async throws -> [LEDSceneEntity] {
        if let number = Int(string.trimmingCharacters(in: .whitespaces)) { return numbered(number) }
        return try await suggestedEntities().filter { $0.name.localizedStandardContains(string) }
    }

    @MainActor private func numbered(_ number: Int) -> [LEDSceneEntity] {
        drivers.filter { driver in
            guard let first = driver.effectIdRange.first, let last = driver.effectIdRange.last, first <= last else { return false }
            return (first...last).contains(number)
        }.map { LEDSceneEntity($0, effect: number) }
    }
}
