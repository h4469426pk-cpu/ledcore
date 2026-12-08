import AppIntents

// Commun aux widgets de l'iPhone et de la montre. Identifiants enregistrés par le système : ne pas les changer.

/// Appareil ou groupe.
struct LEDLightEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Appareil ou groupe"
    static let defaultQuery = LEDLightQuery()

    var id: UUID
    var name: String
    var detail: String
    var icon: String
    init(id: UUID, name: String, detail: String, icon: String) {
        (self.id, self.name, self.detail, self.icon) = (id, name, detail, icon)
    }
    init(_ light: SharedLights.Light) {
        self.init(id: light.id, name: light.name, detail: light.members == nil ? "Appareil" : "Groupe", icon: light.icon)
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(detail)", image: .init(systemName: icon))
    }
}

struct LEDLightQuery: EntityQuery {
    func suggestedEntities() async throws -> [LEDLightEntity] {
        SharedLights.load().lights.map(LEDLightEntity.init)
    }
    /// Un éclairage supprimé garde sa place : sans lui, le widget passerait à un autre sans prévenir.
    func entities(for identifiers: [UUID]) async throws -> [LEDLightEntity] {
        let known = try await suggestedEntities()
        return identifiers.map { id in known.first { $0.id == id } ?? LEDLightEntity(id: id, name: "Supprimé", detail: "À remplacer", icon: "questionmark") }
    }
}

extension SharedLights {
    /// Galerie de widgets, avant le premier appairage.
    static let sample: SharedLights = {
        let bar = SharedLights.Light(id: UUID(), name: "Barre", icon: "light.strip.2.fill", isOn: true, color: RGBColor(r: 255, g: 150, b: 40))
        let desk = SharedLights.Light(id: UUID(), name: "Bureau", icon: "lamp.desk.fill", isOn: true, color: RGBColor(r: 60, g: 190, b: 255))
        let shelf = SharedLights.Light(id: UUID(), name: "Étagère", icon: "lightbulb.fill")
        return SharedLights(lights: [.init(id: UUID(), name: "Salon", icon: "lightbulb.2.fill", members: [bar.id, desk.id, shelf.id]), bar, desk, shelf])
    }()
}
