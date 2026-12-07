import Foundation
import Testing
@testable import LEDCore

final class FakeWatch: WatchChannel {
    var onReady: () -> Void = {}
    var onRequest: (Data) async -> Data = { _ in Data() }
    var onStates: (Data) -> Void = { _ in }
    var isReady = true
    private(set) var configs: [WatchConfig] = []

    func start() {}
    func publish(_ config: Data) throws { configs.append(try JSONDecoder().decode(WatchConfig.self, from: config)) }
    func ask(_ request: WatchRequest) async throws -> WatchReply? {
        try? JSONDecoder().decode(WatchReply.self, from: await onRequest(try JSONEncoder().encode(request)))
    }
}

struct WatchLinkTests {
    let transport = FakeTransport(), watch = FakeWatch(), defaults = temporaryDefaults()
    let model: AppModel
    let bar = UUID(), strip = UUID()
    let on: JSONValue = ["type": "power", "on": true]

    init() throws {
        defaults.set(try JSONEncoder().encode([
            SavedDevice(id: bar, name: "Barre", driverID: "magic-light-bar"),
            SavedDevice(id: strip, name: "Ruban", driverID: "zengge-lednetwf"),
        ]), forKey: "devices")
        model = AppModel(transport: transport, store: try driverStore(), defaults: defaults, watch: watch, shortcutTimeout: .seconds(3))
    }

    func isOn(_ id: UUID) -> Bool { LightState(model.devices.device(id)?.state).isOn }

    @Test func chaqueChangementPartUneSeuleFois() async throws {
        model.publish()
        model.publish()
        #expect(watch.configs.count == 1)
        #expect(watch.configs.last?.devices.map(\.id) == [bar, strip])
        #expect(watch.configs.last?.drivers == [], "les pilotes intégrés sont déjà sur la montre")

        model.devices.rename(bar, to: "Bureau")
        #expect(watch.configs.last?.devices.first?.name == "Bureau")
        model.home.save(LightGroup(name: "Salon", icon: "sofa.fill", members: [bar]))
        model.lighting.toggleFavorite(.white)
        defaults.set("cyber", forKey: "theme.palette")
        try await model.engine.save(DriverFile(
            id: "custom-1", name: "Lampe", ble: .init(write: "FFE1"),
            code: "const driver = { commands: ['power'], encode: (state) => ({ state, writes: [{ bytes: [1] }] }) };"
        ))
        model.publish()
        let last = try #require(watch.configs.last)
        #expect(last.groups.map(\.name) == ["Tout contrôler", "Salon"] && last.favorites == [.white])
        #expect(last.drivers.map(\.id) == ["custom-1"] && last.theme == ["theme.palette": "cyber"])

        let count = watch.configs.count
        watch.onReady()
        #expect(watch.configs.count == count + 1, "montre changée ou app réinstallée : tout est renvoyé")
    }

    @Test func unOrdreDeLaMontreEstExécutéIci() async throws {
        transport.absent = [strip]
        let gone = UUID()
        let reply = try #require(try await watch.ask(WatchRequest(orders: [bar, strip, gone].map { .init(device: $0, commands: [on]) })))
        #expect(transport.hex(bar).last == "7e 04 04 f0 00 01 ff 00 ef")
        #expect(Set(reply.failures.keys) == [strip, gone])
        #expect(LightState(reply.states[bar]).isOn)
        #expect(reply.states[strip] == nil)
        #expect(!model.bridge.isOpen(bar), "app en arrière-plan : liaison libérée")
    }

    @Test func unOrdrePériméEstIgnoré() async throws {
        let old = WatchRequest(date: Date.now.timeIntervalSince1970 - 60, orders: [.init(device: bar, commands: [on])])
        #expect(try await watch.ask(old) == nil)
        #expect(transport.writes.isEmpty)
    }

    @Test func uneScèneAniméeDemandeLAppÀLÉcran() async throws {
        let scene = LightScene(id: UUID(), name: "Test", symbol: "sparkles", cycle: [[on]], animation: .init(id: model.engine.effects[0].id, speed: 50))
        let request = { WatchRequest(orders: [.init(device: bar, commands: [])], animation: scene) }
        #expect(try await watch.ask(request())?.isAnimating == false)
        model.shortcuts.isForeground = true
        #expect(try await watch.ask(request())?.isAnimating == true)
        #expect(model.lighting.running?.devices == [bar])
        model.lighting.stopEffect()
    }

    @Test func lesÉtatsDeLaMontreSontReprisEtConfirmés() throws {
        let date = Date.now.timeIntervalSince1970 - 5
        model.bridge.start()
        model.devices.connectAll()
        try model.devices.send(["type": "brightness", "value": 80], to: strip)
        let before = model.devices.device(strip)?.state
        watch.onStates(try JSONEncoder().encode(WatchStates(date: date, states: [bar: ["power": true], strip: ["power": true, "brightness": 3]])))
        #expect(isOn(bar), "connectée, mais la barre ne dit jamais son état")
        #expect(model.devices.device(strip)?.state == before, "réglé ici depuis")
        #expect(watch.configs.last?.acknowledged == date)
        // Arrivé en double ou en retard.
        watch.onStates(try JSONEncoder().encode(WatchStates(date: date - 1, states: [bar: ["power": false]])))
        #expect(isOn(bar))
    }
}
