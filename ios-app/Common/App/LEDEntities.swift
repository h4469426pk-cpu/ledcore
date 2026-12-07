import AppIntents
import Foundation

extension LEDDeviceEntity {
    init(_ device: SavedDevice) { self.init(id: device.id, name: device.name) }
}

extension LEDSceneEntity {
    init(_ driver: DriverInfo, effect: Int) {
        self.init(
            id: "effect:\(driver.id):\(effect)", name: driver.effects.first { $0.id == effect }?.name ?? "Effet n° \(effect)", detail: driver.name,
            content: .effect(driverID: driver.id, command: ["type": "effect", "id": .number(Double(effect))])
        )
    }

    init(candle driver: DriverInfo) {
        self.init(
            id: "effect:\(driver.id):candle", name: "Bougie", detail: driver.name, symbol: "flame.fill",
            content: .effect(driverID: driver.id, command: ["type": "candle"])
        )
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
