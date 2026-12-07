import Foundation
import Testing
@testable import LEDCore

struct WidgetTests {
    let transport = FakeTransport()
    let shared = temporaryDefaults()
    let model: AppModel
    let bar = UUID(), strip = UUID()

    init() throws {
        let defaults = temporaryDefaults()
        defaults.set(try JSONEncoder().encode([
            SavedDevice(id: bar, name: "Barre", driverID: "magic-light-bar"), SavedDevice(id: strip, name: "Ruban", driverID: "zengge-lednetwf"),
        ]), forKey: "devices")
        model = AppModel(transport: transport, store: try driverStore(), defaults: defaults, shared: shared, shortcutTimeout: .seconds(3))
    }
    var lights: SharedLights { .load(shared) }

    /// Ce que fait le bouton d'un widget, app fermée.
    func tap(_ light: SharedLights.Light) async throws {
        let intent = SetLEDPowerIntent(on: !lights.isOn(light), devices: lights.devices(light).map { LEDDeviceEntity(id: $0.id, name: $0.name) })
        _ = try await AppModel.$override.withValue(model) { try await intent.perform() }
    }

    @Test func unBoutonAllumeEtLeWidgetLeSait() async throws {
        model.publish()
        let group = try #require(lights.main(nil))
        #expect(group.members == [bar, strip] && lights.status(group) == "Tout est éteint")
        try await tap(try #require(lights.light(bar)))
        #expect(transport.connections == [bar], "seul l'appareil touché")
        #expect(lights.light(bar)?.isOn == true && lights.light(bar)?.color != nil)
        #expect(lights.status(group) == "1 sur 2 allumé" && lights.isOn(group))
        try await tap(group)
        #expect(!lights.isOn(group) && lights.light(bar)?.color == nil, "un groupe en partie allumé s'éteint")
    }

    @Test func unÉchecNeChangePasLeWidget() async throws {
        model.publish()
        transport.absent = [bar]
        await #expect(throws: ShortcutFailure.self) { try await tap(try #require(lights.light(bar))) }
        #expect(lights.light(bar)?.isOn == false)
    }

    @Test func unGroupeVideNAllumePasTout() async throws {
        let empty = LightGroup(name: "Vide", icon: "lightbulb", members: [])
        model.home.save(empty)
        model.publish()
        await #expect(throws: ShortcutFailure.self) { try await tap(try #require(lights.light(empty.id))) }
        #expect(transport.connections.isEmpty)
    }

    @Test func choixDesTuiles() throws {
        let a = SharedLights.Light(id: UUID(), name: "A", icon: ""), b = SharedLights.Light(id: UUID(), name: "B", icon: ""), c = SharedLights.Light(id: UUID(), name: "C", icon: "")
        let group = SharedLights.Light(id: UUID(), name: "G", icon: "", members: [c.id, b.id])
        let lights = SharedLights(lights: [group, a, b, c]), gone = UUID()
        #expect(lights.main(nil) == group && lights.main(b.id) == b)
        #expect(lights.main(gone) == nil, "un éclairage supprimé n'en commande pas un autre")
        #expect(lights.tiles([], around: group, count: 2).map(\.name) == ["C", "B"])
        #expect(lights.tiles([], around: a, count: 2).map(\.name) == ["G", "B"])
        #expect(lights.tiles([], around: nil, count: 4).map(\.name) == ["G", "A", "B", "C"])
        #expect(lights.tiles([a.id, gone], around: group, count: 2).map(\.name) == ["A"])
        #expect(SharedLights.id(SharedLights.url(a.id)) == a.id)
        #expect(SharedLights.id(URL(string: "https://light/\(a.id)")!) == nil)
    }
}
