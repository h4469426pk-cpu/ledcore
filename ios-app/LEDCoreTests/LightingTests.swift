import Foundation
import Testing
@testable import LEDCore

struct LightingTests {
    let transport = FakeTransport()
    let defaults = temporaryDefaults()
    let devices: DeviceController
    let lighting: LightingController
    let bar = UUID(), strip = UUID()

    init() throws {
        let log = LogStore()
        let bridge = BLEBridge(transport: transport, log: log, timeout: .milliseconds(200)) { _ in await Task.yield() }
        let store = try BundleStore(directory: temporaryDirectory(), embedded: embeddedBundle())
        devices = DeviceController(engine: CoreEngine(store: store, host: .inert), bridge: bridge, log: log, defaults: defaults)
        lighting = LightingController(devices: devices, defaults: defaults, frameInterval: .milliseconds(10))
        bridge.start()
        devices.add(Discovery(id: bar, name: "Barre", rssi: -40, serviceUUIDs: []), driverID: "magic-light-bar")
        devices.add(Discovery(id: strip, name: "Ruban", rssi: -40, serviceUUIDs: []), driverID: "zengge-lednetwf")
    }

    func state(_ id: UUID) -> LightState { LightState(devices.device(id)?.state) }

    @Test func uneCouleurPourTousLesModèles() async {
        lighting.send(RGBColor(r: 0, g: 255, b: 0))
        #expect(await eventually { transport.hex(bar).last == "7e 00 05 03 00 ff 00 00 ef" })
        #expect(await eventually { transport.hex(strip).last?.contains("31 00 ff 00") == true })
    }

    @Test func seulsLesAppareilsVisésRéagissent() {
        lighting.setFocus([bar])
        #expect(lighting.targets.map(\.id) == [bar])
        lighting.send(RGBColor(r: 255, g: 0, b: 0))
        #expect(state(bar).rgb == RGBColor(r: 255, g: 0, b: 0))
        #expect(state(strip).rgb == .white)
        lighting.send(["type": "power", "on": false], to: [strip])
        #expect(state(strip).power == false && state(bar).power == true, "une tuile agit sans changer l'écran ouvert")
        lighting.setFocus([])
        lighting.send(RGBColor(r: 0, g: 0, b: 255))
        #expect(state(bar).rgb == RGBColor(r: 255, g: 0, b: 0), "un groupe vide ne pilote rien")
    }

    @Test func lEffetContinueSurLesAutresAppareils() async {
        lighting.start(devices.engine.effects[2])
        lighting.send(["type": "power", "on": false], to: [strip])
        #expect(lighting.running?.devices == [bar])
        try? await Task.sleep(for: .milliseconds(50))
        #expect(state(strip).power == false, "l'animation ne rallume pas l'appareil éteint")
        lighting.setFocus([strip])
        #expect(lighting.current == nil)
        lighting.send(["type": "power", "on": false], to: [bar])
        #expect(lighting.running == nil)
    }

    @Test func uneCommandePropreAuRubanNAtteintPasLaBarre() {
        lighting.send(["type": "candle"])
        #expect(lighting.problem == nil)
        #expect(state(bar).look == .color)
        #expect(state(strip).look == .candle(speed: 50))
    }

    @Test func lEffetLogicielAnimeToutPuisRendLaCouleurDOrigine() async throws {
        let origin = RGBColor(r: 10, g: 20, b: 200)
        lighting.send(origin)
        let effects = devices.engine.effects
        #expect(effects.map(\.id) == ["breathe", "rainbow", "wave", "fire"])
        lighting.start(effects[2])
        #expect(await eventually { state(bar).rgb != origin && state(strip).rgb != origin })
        #expect(state(bar).rgb != state(strip).rgb, "la vague est décalée d'un appareil à l'autre")
        lighting.start(effects[3])
        lighting.send(["type": "brightness", "value": 40])
        #expect(lighting.running?.effect.id == "fire", "la luminosité n'arrête pas l'effet")
        lighting.stopEffect()
        #expect(state(bar).rgb == origin && state(strip).rgb == origin)
        #expect(lighting.running == nil)
    }

    @Test func uneScèneRetrouveChaqueRéglage() async {
        lighting.setFocus([bar])
        lighting.send(["type": "white", "kelvin": 2000])
        lighting.setFocus([strip])
        lighting.send(["type": "effect", "id": 0x26, "speed": 70])
        lighting.setFocus(nil)
        lighting.saveScene(named: "Soirée")
        lighting.send(["type": "power", "on": false])
        let reloaded = LightingController(devices: devices, defaults: defaults)
        reloaded.activate(reloaded.scenes[0])
        #expect(state(bar).look == .white(kelvin: 2000) && state(bar).power == true)
        #expect(state(strip).look == .effect(id: 0x26, speed: 70) && state(strip).power == true)
    }

    @Test func scènesFournies() {
        #expect(Set(LightScene.presets.map(\.id)).count == LightScene.presets.count)
        for scene in LightScene.presets {
            lighting.activate(scene)
            #expect(lighting.problem == nil, "\(scene.name)")
            #expect((lighting.running != nil) == (scene.animation != nil))
        }
        lighting.activate(LightScene.presets[2])
        #expect(state(bar).rgb != state(strip).rgb)
    }

    @Test func conversionsDeCouleur() {
        for rgb in [RGBColor(r: 255, g: 0, b: 0), RGBColor(r: 12, g: 200, b: 77), RGBColor(r: 255, g: 0, b: 160), .black, .white] {
            #expect(HSVColor(rgb).rgb == rgb)
        }
        for rgb in [RGBColor.white, .black, RGBColor(r: 255, g: 220, b: 0), RGBColor(r: 0, g: 0, b: 255)] {
            #expect(rgb.readable(onDark: true).luminance >= 0.175)
            #expect(rgb.readable(onDark: false).luminance <= 0.183, "4,5:1 sur fond blanc")
        }
    }
}
