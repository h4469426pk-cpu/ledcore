import Foundation

/// Ce que l'app montre aux widgets : appareils et groupes, dans l'ordre de Pilotage, avec leur dernier état connu.
nonisolated struct SharedLights: Codable, Equatable, Sendable {
    struct Light: Codable, Equatable, Identifiable, Sendable {
        var id: UUID
        var name: String
        var icon: String
        /// Pour un groupe, voir `SharedLights.isOn`.
        var isOn = false
        /// nil : éteint, groupe, ou couleurs décidées par l'appareil.
        var color: RGBColor?
        /// nil : un appareil.
        var members: [UUID]?
    }

    /// Le même que dans LEDCore.entitlements et LEDCoreWidgets.entitlements.
    static let group = "group.com.ledcore.shared"
    private static let key = "lights"
    static var defaults: UserDefaults? { UserDefaults(suiteName: group) }

    var lights: [Light] = []

    static func load(_ defaults: UserDefaults? = defaults) -> SharedLights {
        defaults?.data(forKey: key).flatMap { try? JSONDecoder().decode(SharedLights.self, from: $0) } ?? SharedLights()
    }
    func save(_ defaults: UserDefaults?) {
        if let data = try? JSONEncoder().encode(self) { defaults?.set(data, forKey: Self.key) }
    }

    func light(_ id: UUID) -> Light? { lights.first { $0.id == id } }
    /// Les membres d'un groupe, ou l'appareil lui-même.
    func devices(_ light: Light) -> [Light] { light.members.map { $0.compactMap(self.light) } ?? [light] }
    func isOn(_ light: Light) -> Bool { devices(light).contains(where: \.isOn) }

    func status(_ light: Light) -> String {
        let devices = devices(light), lit = devices.filter(\.isOn).count
        if light.members == nil { return lit > 0 ? "Allumé" : "Éteint" }
        return lit == 0 ? "Tout est éteint" : "\(lit) sur \(devices.count) allumé\(lit > 1 ? "s" : "")"
    }

    /// Sans choix : la première tuile de Pilotage. Un choix supprimé depuis ne doit pas en commander un autre.
    func main(_ id: UUID?) -> Light? { id.map(light) ?? lights.first }

    /// Tuiles choisies ; à défaut, les membres du groupe affiché, ou les autres éclairages.
    func tiles(_ chosen: [UUID], around main: Light?, count: Int) -> [Light] {
        let found = !chosen.isEmpty ? chosen.compactMap(light) : main?.members != nil ? devices(main!) : lights.filter { $0.id != main?.id }
        return Array(found.prefix(count))
    }

    // MARK: Ouverture de l'app

    /// Lien interne aux widgets : iOS le remet à l'app sans schéma déclaré, aucune autre app ne peut donc l'envoyer.
    static func url(_ id: UUID) -> URL { URL(string: "ledcore://light/\(id.uuidString)")! }
    static func id(_ url: URL) -> UUID? { url.scheme == "ledcore" && url.host() == "light" ? UUID(uuidString: url.lastPathComponent) : nil }
}
