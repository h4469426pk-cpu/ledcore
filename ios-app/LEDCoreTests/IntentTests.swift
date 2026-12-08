import AppIntents
import Foundation
import Testing
@testable import LEDCore

/// Chaque test part d'une app qui vient d'être réveillée : Bluetooth arrêté, aucun appareil connecté.
struct IntentTests {
    let transport = FakeTransport()
    let model: AppModel
    let bar = UUID(), strip = UUID()

    init() throws {
        let defaults = temporaryDefaults()
        defaults.set(try JSONEncoder().encode([
            SavedDevice(id: bar, name: "Barre", driverID: "magic-light-bar"),
            SavedDevice(id: strip, name: "Ruban", driverID: "zengge-lednetwf"),
        ]), forKey: "devices")
        let store = try driverStore()
        model = AppModel(transport: transport, store: store, defaults: defaults, shortcutTimeout: .seconds(3))
    }

    func run(_ intent: some AppIntent) async throws {
        _ = try await AppModel.$override.withValue(model) { try await intent.perform() }
    }
    func device(_ id: UUID) -> LEDDeviceEntity { LEDDeviceEntity(model.devices.device(id)!) }
    func scene(_ id: String) async throws -> LEDSceneEntity {
        try #require(try await AppModel.$override.withValue(model) { try await LEDSceneQuery().entities(for: [id]) }.first)
    }
    /// Sans l'ouverture de session : mise à l'heure de la barre ; état, heure, horloge et horaires du ruban.
    func frames(_ id: UUID) -> [String] { Array(transport.hex(id).dropFirst(id == bar ? 1 : 4)) }
    func expectReleased(_ ids: UUID...) {
        #expect(Set(transport.connections) == Set(ids), "connexion directe, aux seuls appareils concernés")
        #expect(Set(transport.disconnections) == Set(ids), "liaison libérée")
        #expect(transport.scans == 0, "aucune recherche")
        for id in ids { #expect(model.bridge.links[id] == .disconnected && !model.bridge.isOpen(id)) }
    }

    @Test func alimentation() async throws {
        try await run(SetLEDPowerIntent(on: true))
        #expect(frames(bar) == ["7e 04 04 f0 00 01 ff 00 ef"])
        #expect(frames(strip).first?.contains("3b 23") == true)
        expectReleased(bar, strip)
        try await run(SetLEDPowerIntent(on: false))
        #expect(frames(bar).last == "7e 04 04 00 00 00 ff 00 ef")
    }

    @Test(arguments: [("ff8800", "ff 88 00"), ("FF0000", "ff 00 00"), ("white-7000", "c3 e1 ff")])
    func couleur(_ code: String, _ rgb: String) async throws {
        let intent = SetLEDColorIntent()
        intent.color = try #require(LEDColorEntity(code: code))
        intent.devices = [device(bar)]
        try await run(intent)
        #expect(frames(bar) == ["7e 04 04 f0 00 01 ff 00 ef", "7e 00 05 03 \(rgb) 00 ef"])
        expectReleased(bar)
    }

    @Test func luminosité() async throws {
        let intent = SetLEDBrightnessIntent()
        intent.brightness = 40
        try await run(intent)
        #expect(frames(bar).last == "7e 04 01 28 01 ff ff 00 ef")
        #expect(frames(strip).last?.contains("31 66 66 66") == true)
        expectReleased(bar, strip)
    }

    @Test func scèneEnregistréeEtFournie() async throws {
        model.lighting.saveScene(named: "Soirée")
        let intent = ActivateLEDSceneIntent()
        intent.scene = try await scene("scene:\(model.lighting.scenes[0].id)")
        #expect(intent.scene.name == "Soirée")
        try await run(intent)
        #expect(frames(bar).contains("7e 00 05 03 ff ff ff 00 ef"))
        expectReleased(bar, strip)
        intent.scene = try await scene("scene:\(LightScene.presets[2].id)")
        try await run(intent)
        #expect(frames(bar).last == "7e 00 05 03 ff 00 a0 00 ef")
        #expect(frames(strip).last?.contains("31 00 c8 ff") == true)
    }

    @Test func effetMatériel() async throws {
        let intent = ActivateLEDSceneIntent()
        intent.scene = try await scene("effect:zengge-lednetwf:37")
        intent.speed = 100
        try await run(intent)
        #expect(frames(strip).last?.contains("38 25 01 64") == true)
        expectReleased(strip)
        intent.devices = [device(bar)]
        await #expect(throws: ShortcutFailure.self, "cet effet n'existe pas sur la barre") { try await run(intent) }
        intent.scene = try await scene("effect:magic-light-bar:17")
        try await run(intent)
        #expect(frames(bar).contains("7e 05 03 11 06 ff ff 00 ef"))
    }

    @Test func uneAnimationNeTourneQuAppÀLÉcran() async throws {
        let intent = ActivateLEDSceneIntent()
        intent.scene = try await scene("scene:\(LightScene.presets[3].id)")
        try await run(intent)
        #expect(model.lighting.running == nil)
        expectReleased(bar, strip)
        model.shortcuts.isForeground = true
        try await run(intent)
        #expect(model.lighting.running?.effect.id == "wave")
        model.lighting.stopEffect()
    }

    @Test func unPiloteCrééAuLaboratoireObéitAuxRaccourcis() async throws {
        let lamp = UUID(), rgb: [FrameToken] = [.byte(0x56), .variable(.r), .variable(.g), .variable(.b)]
        try await model.engine.save(DriverFile(id: "custom-lab", name: "Lampe", ble: .init(write: "FF01"), code: "", formulas: .init(setColor: rgb)))
        model.devices.add(Discovery(id: lamp, name: "Lampe", rssi: -40, serviceUUIDs: []), driverID: "custom-lab")
        model.devices.disconnect(lamp)
        let color = SetLEDColorIntent(), brightness = SetLEDBrightnessIntent()
        color.color = try #require(LEDColorEntity(code: "ff8800"))
        color.devices = [device(lamp)]
        try await run(color)
        #expect(transport.hex(lamp).last == "56 ff 88 00")
        brightness.brightness = 50
        brightness.devices = [device(lamp)]
        try await run(brightness)
        #expect(transport.hex(lamp).last == "56 80 44 00")
        try await run(SetLEDPowerIntent(on: false))
        #expect(transport.hex(lamp).last == "56 00 00 00")
        #expect(model.bridge.links[lamp] == .disconnected, "liaison libérée")
    }

    @Test func trameBrute() async throws {
        let intent = SendRawBLEHexIntent()
        intent.device = device(bar)
        intent.hex = "7E0404F00001FF00EF"
        try await run(intent)
        #expect(frames(bar) == ["7e 04 04 f0 00 01 ff 00 ef"])
        expectReleased(bar)
        intent.hex = "7e 0"
        await #expect(throws: ShortcutFailure.self) { try await run(intent) }
        #expect(transport.connections.count == 1, "refusée avant toute connexion")
    }

    @Test func unRaccourciNArrêtePasLEffetDesAutresAppareils() async throws {
        model.shortcuts.isForeground = true
        model.bridge.start()
        model.devices.connectAll()
        model.lighting.start(model.engine.effects[2])
        let intent = SetLEDPowerIntent(on: false)
        intent.devices = [device(bar)]
        try await run(intent)
        #expect(model.lighting.running?.devices == [strip])
        model.lighting.stopEffect()
    }

    // MARK: Délais et liaisons

    @Test func délaiStrictDeCinqSecondes() async throws {
        let store = try driverStore()
        let defaults = temporaryDefaults()
        defaults.set(try JSONEncoder().encode([SavedDevice(id: bar, name: "Barre", driverID: "magic-light-bar")]), forKey: "devices")
        let standard = AppModel(transport: transport, store: store, defaults: defaults)
        transport.absent = [bar]
        let began = ContinuousClock.now
        await #expect(throws: ShortcutFailure.self) {
            _ = try await AppModel.$override.withValue(standard) { try await SetLEDPowerIntent(on: true).perform() }
        }
        let elapsed = ContinuousClock.now - began
        #expect(elapsed > .seconds(4.5) && elapsed < .seconds(5.1), "\(elapsed)")
        #expect(transport.disconnections == [bar], "la connexion en attente est annulée")
    }

    @Test func unAppareilAbsentNEmpêchePasLesAutres() async throws {
        transport.absent = [strip]
        try await run(SetLEDPowerIntent(on: true))
        #expect(frames(bar) == ["7e 04 04 f0 00 01 ff 00 ef"])
        expectReleased(bar, strip)
    }

    @Test func uneÉcritureMuetteRespecteLeDélai() async {
        transport.answersWrites = false
        let began = ContinuousClock.now
        await #expect(throws: ShortcutFailure.self) { try await run(SetLEDPowerIntent(on: true)) }
        #expect(ContinuousClock.now - began < .seconds(3.2))
        #expect(!model.bridge.isOpen(bar) && !model.bridge.isOpen(strip))
    }

    @Test func bluetoothÉteintÉchoueToutDeSuite() async {
        transport.availability = .poweredOff
        let began = ContinuousClock.now
        await #expect(throws: ShortcutFailure.self) { try await run(SetLEDPowerIntent(on: true)) }
        #expect(ContinuousClock.now - began < .seconds(2.9), "sans attendre le délai de 3 s")
    }

    @Test func lesLiaisonsDeLAppRestentOuvertes() async throws {
        model.bridge.start()
        model.devices.connectAll()
        try await run(SetLEDPowerIntent(on: true))
        #expect(transport.disconnections.isEmpty)
        #expect(model.bridge.links[bar] == .ready)
    }

    @Test func lAppOuverteEntreTempsGardeLaLiaison() async throws {
        model.shortcuts.isForeground = true
        try await run(SetLEDPowerIntent(on: true))
        #expect(transport.disconnections.isEmpty)
    }

    @Test func deuxRaccourcisSimultanésPartagentLaLiaison() async throws {
        let color = SetLEDColorIntent()
        color.color = LEDColorEntity.presets[0]
        async let first: Void = run(SetLEDPowerIntent(on: true))
        async let second: Void = run(color)
        _ = try await (first, second)
        #expect(transport.connections.count == 2 && transport.disconnections.count == 2)
        #expect(frames(bar).contains("7e 00 05 03 ff 00 00 00 ef"))
    }

    // MARK: Entités

    @Test func recherches() async throws {
        #expect(try await LEDColorQuery().entities(matching: "#1a2B3c").map(\.id) == ["1A2B3C"])
        #expect(try await LEDColorQuery().entities(matching: "blanc").count == 3)
        #expect(LEDColorEntity(code: "12345") == nil && LEDColorEntity(code: "GG0000") == nil)
        for color in LEDColorEntity.presets { #expect(LEDColorEntity(code: color.id)?.name == color.name && color.command != .null) }
        try await AppModel.$override.withValue(model) {
            #expect(try await LEDDeviceQuery().suggestedEntities().map(\.name) == ["Barre", "Ruban"])
            #expect(try await LEDDeviceQuery().entities(matching: "rub").map(\.id) == [strip])
            let all = try await LEDSceneQuery().suggestedEntities()
            #expect(Set(all.map(\.id)).count == all.count)
            #expect(try await LEDSceneQuery().entities(for: all.map(\.id)).count == all.count)
            #expect(try await LEDSceneQuery().entities(matching: "200").map(\.id) == ["effect:magic-light-bar:200"])
            #expect(try await LEDSceneQuery().entities(for: ["effect:magic-light-bar:999", "scene:x"]).isEmpty)
        }
    }
}
