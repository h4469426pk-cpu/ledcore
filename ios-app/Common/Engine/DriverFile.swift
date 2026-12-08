import CryptoKit
import Foundation

/// Un pilote complet, tel qu'il est gardé, modifié, exporté et importé. Voir `Manifest` dans led-drivers/src/types.ts.
nonisolated struct DriverFile: Codable, Equatable, Identifiable, Sendable {
    enum WriteMode: String, Codable, CaseIterable, Sendable {
        case auto, withResponse, withoutResponse
        var label: String {
            switch self {
            case .auto: "Auto"
            case .withResponse: "Avec réponse"
            case .withoutResponse: "Sans réponse"
            }
        }
    }
    struct BLE: Codable, Equatable, Sendable {
        var service = ""
        var write = ""
        var notify = ""
        var writeMode = WriteMode.auto
        var intervalMs = 40
    }
    struct Invalid: LocalizedError, Equatable {
        var reason: String
        var errorDescription: String? { reason }
    }

    static let format = 1
    static let maxSize = 512 * 1024

    var format = Self.format
    var id = Self.newID()
    var name = ""
    var brand = ""
    var author = ""
    var version = "1.0"
    var icon = "lightbulb.led.fill"
    var keywords: [String] = []
    var serviceUUIDs: [String] = []
    var ble = BLE()
    var code = Self.template
    /// Trames composées au Laboratoire : elles passent avant les fonctions du code, qui peut alors être vide.
    var formulas: DriverFormulas?

    static func newID() -> String { "custom-\(UUID().uuidString.lowercased())" }

    /// Contenu enregistré, pour savoir quelle version a produit un rapport.
    var fingerprint: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let hash = SHA256.hash(data: (try? encoder.encode(self)) ?? Data()).map { String(format: "%02x", $0) }.joined()
        return "\(version) \(hash.prefix(12))"
    }

    func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    /// Lit un fichier partagé, venu d'un inconnu : tout y est vérifié avant usage.
    static func read(_ data: Data) throws -> DriverFile {
        guard data.count <= maxSize else { throw Invalid(reason: "Fichier trop gros pour un pilote.") }
        do { return try JSONDecoder().decode(DriverFile.self, from: data).validated() }
        catch is DecodingError { throw Invalid(reason: "Ce n'est pas un pilote LEDCore.") }
    }

    /// Copie nettoyée, ou la raison du refus.
    func validated() throws -> DriverFile {
        guard format <= Self.format else { throw Invalid(reason: "Pilote créé par une version plus récente de LEDCore.") }
        var file = self
        // L'identifiant sert de nom de fichier et figure dans ceux des raccourcis.
        guard id.wholeMatch(of: /[a-z0-9-]{1,64}/) != nil else { throw Invalid(reason: "Identifiant de pilote invalide.") }
        func clean(_ text: String) -> String { String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)) }
        file.name = clean(name)
        file.brand = clean(brand)
        file.author = clean(author)
        file.version = clean(version)
        guard !file.name.isEmpty else { throw Invalid(reason: "Donnez un nom au pilote.") }
        file.keywords = Self.unique(keywords.map(clean))
        file.serviceUUIDs = Self.unique(try serviceUUIDs.filter { !clean($0).isEmpty }.map { try Self.uuid($0, "Service annoncé") })
        file.ble.service = try Self.uuid(ble.service, "Service")
        file.ble.write = try Self.uuid(ble.write, "Caractéristique d'écriture")
        file.ble.notify = try Self.uuid(ble.notify, "Caractéristique de notification")
        guard !file.ble.write.isEmpty else { throw Invalid(reason: "Indiquez la caractéristique d'écriture.") }
        file.ble.intervalMs = min(max(ble.intervalMs, 5), 2000)
        guard code.utf8.count <= Self.maxSize / 2 else { throw Invalid(reason: "Code trop long.") }
        if formulas?.functions.isEmpty == true { file.formulas = nil }
        return file
    }

    static func unique(_ words: [String]) -> [String] {
        words.reduce(into: []) { kept, word in
            if !word.isEmpty, !kept.contains(where: { $0.caseInsensitiveCompare(word) == .orderedSame }) { kept.append(word) }
        }
    }

    /// Écriture d'iOS : « FFF3 » ou l'UUID entier, en majuscules. `CBUUID` ferait planter l'app sur tout autre texte.
    static func uuid(_ text: String, _ field: String) throws -> String {
        var uuid = text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if uuid.isEmpty { return "" }
        // Sans expression régulière : trop lent, chaque fiche est relue plusieurs fois au lancement.
        if uuid.utf8.count == 36, uuid.hasPrefix("0000"), uuid.hasSuffix("-0000-1000-8000-00805F9B34FB") { uuid = String(uuid.dropFirst(4).prefix(4)) }
        let short = [4, 8].contains(uuid.utf8.count) && uuid.utf8.allSatisfy { (48...57).contains($0) || (65...70).contains($0) }
        guard short || (uuid.utf8.count == 36 && UUID(uuidString: uuid) != nil)
        else { throw Invalid(reason: "\(field) : « \(text) » n'est pas un UUID (FFF3, ou 36 caractères).") }
        return uuid
    }

    static let template = """
        // Outils : kit.write(octets, { delayAfterMs, coalesce }), kit.parseHex('7e 04'), kit.toHex(octets),
        // kit.sum8(octets), kit.byte(n), kit.percent(n), kit.scale(rgb, %), kit.kelvinToRgb(k), host.log(texte)

        const power = (on) => kit.write([0x7e, 0x04, 0x04, on ? 0xf0 : 0x00, 0x00, on ? 0x01 : 0x00, 0xff, 0x00, 0xef]);

        // coalesce : dans la file, seule la dernière trame de même nom est envoyée (curseurs).
        const color = ({ r, g, b }) =>
          kit.write([0x7e, 0x00, 0x05, 0x03, r, g, b, 0x00, 0xef], { coalesce: 'color' });

        const brightness = (value) =>
          kit.write([0x7e, 0x04, 0x01, value, 0x01, 0xff, 0xff, 0x00, 0xef], { coalesce: 'brightness' });

        const driver = {
          // Ce que l'app peut demander. Aussi possibles : 'white', 'effect', 'query', 'syncClock'…
          commands: ['connect', 'power', 'color', 'brightness', 'raw'],
          // Avec la commande 'effect' : effects: [{ id: 1, name: 'Arc-en-ciel' }],

          // Renvoie le nouvel état affiché et les trames à envoyer.
          encode(state, command) {
            switch (command.type) {
              case 'connect': // Juste après la connexion : trames d'initialisation, s'il en faut.
                return { state, writes: [] };
              case 'power':
                return { state: { ...state, power: command.on }, writes: [power(command.on)] };
              case 'color': {
                const rgb = { r: kit.byte(command.r), g: kit.byte(command.g), b: kit.byte(command.b) };
                return { state: { ...state, power: true, rgb, look: { kind: 'color' } }, writes: [color(rgb)] };
              }
              case 'brightness': {
                const value = kit.percent(command.value);
                return { state: { ...state, brightness: value }, writes: [brightness(value)] };
              }
              case 'raw':
                return { state, writes: [kit.write(kit.parseHex(command.hex))] };
              default:
                throw new Error(`Commande « ${command.type} » non prise en charge`);
            }
          },

          // Notification reçue : le nouvel état, ou null si elle n'apprend rien.
          decode(state, bytes) {
            return null;
          },
        };

        """
}

nonisolated extension DriverFile {
    /// Un fichier écrit à la main peut se limiter au nom, au canal d'écriture et au code.
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func value<Value: Decodable>(_ key: CodingKeys, _ fallback: Value) throws -> Value { try c.decodeIfPresent(Value.self, forKey: key) ?? fallback }
        self.init(
            format: try value(.format, Self.format), id: try value(.id, Self.newID()), name: try c.decode(String.self, forKey: .name),
            brand: try value(.brand, ""), author: try value(.author, ""), version: try value(.version, "1.0"),
            icon: try value(.icon, "lightbulb.led.fill"), keywords: try value(.keywords, []), serviceUUIDs: try value(.serviceUUIDs, []),
            ble: try c.decode(BLE.self, forKey: .ble), code: try c.decodeIfPresent(String.self, forKey: .code) ?? "", formulas: try c.decodeIfPresent(DriverFormulas.self, forKey: .formulas)
        )
    }
}

nonisolated extension DriverFile.BLE {
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            service: try c.decodeIfPresent(String.self, forKey: .service) ?? "", write: try c.decode(String.self, forKey: .write),
            notify: try c.decodeIfPresent(String.self, forKey: .notify) ?? "",
            writeMode: try c.decodeIfPresent(DriverFile.WriteMode.self, forKey: .writeMode) ?? .auto,
            intervalMs: try c.decodeIfPresent(Int.self, forKey: .intervalMs) ?? 40
        )
    }
}
