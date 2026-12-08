import AppIntents
import Foundation
import Testing
@testable import LEDCore

final class FakePhone: PhoneChannel {
    var onConfig: (Data) -> Void = { _ in }
    var onReachable: () -> Void = {}
    var isReachable = false
    /// nil : la liaison tombe pendant l'envoi.
    var answer: ((WatchRequest) -> WatchReply)?
    private(set) var requests: [WatchRequest] = []
    private(set) var reports: [WatchStates] = []

    func start() async {}
    func request(_ data: Data) async throws -> Data {
        let request = try JSONDecoder().decode(WatchRequest.self, from: data)
        requests.append(request)
        while holds { try await Task.sleep(for: .milliseconds(5)) }
        guard let answer else { throw CancellationError() }
        return try JSONEncoder().encode(answer(request))
    }
    /// Laisse l'ordre en route jusqu'à `release`.
    var holds = false
    func report(_ states: Data) { reports.append(try! JSONDecoder().decode(WatchStates.self, from: states)) }
    func send(_ config: WatchConfig) throws { onConfig(try JSONEncoder().encode(config)) }
}

struct WatchTests {
    let transport = FakeTransport(), phone = FakePhone(), defaults = temporaryDefaults(), shared = temporaryDefaults()
    let model: AppModel
    let bar = UUID(), strip = UUID(), shelf = UUID()
    /// Identifiants des mêmes appareils, vus par la montre.
    let localBar = UUID(), localStrip = UUID(), localShelf = UUID()
    let off: JSONValue = ["type": "power", "on": false], on: JSONValue = ["type": "power", "on": true]

    init() throws {
        model = AppModel(transport: transport, store: try driverStore(), phone: phone, defaults: defaults, shared: shared, shortcutTimeout: .seconds(5), patience: .seconds(5))
    }

    var config: WatchConfig {
        WatchConfig(devices: [
            SavedDevice(id: bar, name: "Barre", driverID: "magic-light-bar"),
            SavedDevice(id: strip, name: "Ruban", driverID: "zengge-lednetwf"),
            SavedDevice(id: shelf, name: "Étagère", driverID: "zengge-lednetwf"),
        ], date: 1)
    }
    func configure(_ config: WatchConfig? = nil) async throws {
        try phone.send(config ?? self.config)
        #expect(await eventually { defaults.double(forKey: "watch.config") == (config ?? self.config).date })
    }
    func pairAll() { for (id, local) in [(bar, localBar), (strip, localStrip), (shelf, localShelf)] { model.transport.pair(id, with: local) } }
    func order(_ id: UUID, _ command: JSONValue) -> WatchRouter.Order { (model.devices.device(id)!, [command]) }
    func isOn(_ id: UUID) -> Bool { LightState(model.devices.device(id)?.state).isOn }

    // MARK: Configuration

    @Test func laConfigurationDeLIPhoneRemplaceCelleDeLaMontre() async throws {
        let group = LightGroup(name: "Salon", icon: "sofa.fill", members: [bar])
        let scene = LightScene(id: UUID(), name: "Film", symbol: "film", cycle: [[on]])
        let driver = DriverFile(
            id: "custom-1", name: "Lampe", keywords: ["LAMP"], ble: .init(write: "FFE1"),
            code: "const driver = { commands: ['power'], encode(state) { return { state, writes: [{ bytes: [7] }] }; } };"
        )
        var full = config
        (full.groups, full.tiles, full.scenes) = ([group], [.init(id: group.id)], [scene])
        (full.favorites, full.drivers, full.theme, full.date) = ([.white], [driver], ["theme.palette": "cyber"], 2)
        try await configure(full)
        #expect(model.isConfigured)
        #expect(model.devices.devices == full.devices)
        #expect(model.home.groups == [group] && model.lighting.scenes == [scene] && model.lighting.favorites == [.white])
        #expect(try model.engine.encode(driver: "custom-1", state: nil, command: on).writes.first?.bytes == [7])
        #expect(defaults.string(forKey: "theme.palette") == "cyber")

        // En retard : ignorée.
        try phone.send(config)
        var next = config
        next.date = 3
        next.devices.removeLast()
        pairAll()
        try await configure(next)
        #expect(model.devices.devices.map(\.id) == [bar, strip])
        #expect(model.transport.pairs[shelf] == nil, "un appareil dissocié sur l'iPhone l'est aussi ici")
        #expect(model.engine.drivers.map(\.id) == ["zengge-lednetwf", "magic-light-bar"])
        #expect(defaults.string(forKey: "theme.palette") == nil)
    }

    @Test func unPiloteQuiBoucleEstCoupéEtRemplacé() async throws {
        func lamp(_ byte: Int, _ fault: String = "") -> DriverFile {
            DriverFile(id: "custom-1", name: "Lampe", ble: .init(write: "FFE1"), code: """
                const driver = { commands: ['power'], encode(state) { \(fault); return { state, writes: [{ bytes: [\(byte)] }] }; } };
                """)
        }
        try await model.engine.save(lamp(1))
        try await model.engine.save(lamp(2, "if (state.piège) { for (;;) { try { for (;;); } catch {} } }"))
        #expect(try model.engine.encode(driver: "custom-1", state: ["piège": true], command: on).writes.first?.bytes == [1])
        #expect(model.engine.problems["custom-1"]?.contains("ne répond pas") == true)
    }

    // MARK: Chemins

    @Test func lIPhoneJoignableExécuteLOrdre() async throws {
        try await configure()
        pairAll()
        phone.isReachable = true
        phone.answer = { request in
            #expect(isOnScreen(bar), "l'écran réagit avant la réponse")
            return WatchReply(states: Dictionary(uniqueKeysWithValues: request.orders.map { ($0.device, ["power": true, "brightness": 40]) }))
        }
        #expect(try await model.shortcuts.run([order(bar, on)]).isEmpty)
        #expect(phone.requests.map(\.orders) == [[.init(device: bar, commands: [on])]])
        #expect(transport.connections.isEmpty, "la barre n'accepte qu'une liaison : elle reste à l'iPhone")
        #expect(LightState(model.devices.device(bar)?.state).brightness == 40)
        #expect(model.shortcuts.route == .phone && model.shortcuts.expected.isEmpty && phone.reports.isEmpty)
    }
    func isOnScreen(_ id: UUID) -> Bool { model.shortcuts.state(model.devices.device(id)!).isOn }

    @Test(arguments: [true, false])
    func sansIPhoneLaMontreEnvoieElleMême(_ cutDuringSend: Bool) async throws {
        try await configure()
        pairAll()
        phone.isReachable = cutDuringSend
        #expect(try await model.shortcuts.run([order(bar, on)]).isEmpty)
        #expect(phone.requests.count == (cutDuringSend ? 1 : 0))
        #expect(transport.connections == [localBar] && transport.disconnections == [localBar])
        #expect(transport.hex(localBar).last == "7e 04 04 f0 00 01 ff 00 ef")
        #expect(model.shortcuts.route == .direct && isOn(bar))
        #expect(phone.reports.last?.states.keys.map(\.self) == [bar], "l'iPhone apprendra le nouvel état")
    }

    @Test func iPhoneJoignableMaisLoinDesLED() async throws {
        try await configure()
        model.transport.pair(bar, with: localBar)
        phone.isReachable = true
        phone.answer = { WatchReply(failures: Dictionary(uniqueKeysWithValues: $0.orders.map { ($0.device, "hors de portée") })) }
        let problems = try await model.shortcuts.run([order(bar, on), order(strip, on)])
        #expect(transport.connections == [localBar])
        #expect(problems == ["Ruban : hors de portée"], "pas associé à la montre : la raison donnée par l'iPhone")
    }

    @Test func sansIPhoneNiAssociationLOrdreÉchoueClairement() async throws {
        try await configure()
        await #expect { try await model.shortcuts.run([order(bar, on)]) } throws: { $0.localizedDescription.contains("associé à la montre") }
        #expect(!isOn(bar) && model.shortcuts.expected.isEmpty && transport.connections.isEmpty)
    }

    @Test func jamaisPlusDeDeuxLiaisons() async throws {
        try await configure()
        pairAll()
        model.shortcuts.isForeground = true
        #expect(try await model.shortcuts.run([order(bar, on), order(strip, on), order(shelf, on)]).isEmpty)
        #expect(Set(transport.connections) == [localBar, localStrip, localShelf])
        #expect(model.devices.devices.filter { model.bridge.isOpen($0.id) }.count == 2)
        #expect(isOn(bar) && isOn(strip) && isOn(shelf))
        // L'iPhone revient : il reprend la main.
        phone.onReachable()
        #expect(model.devices.devices.allSatisfy { !model.bridge.isOpen($0.id) })
    }

    @Test func unÉtatPlusAncienNeRemplacePasCeluiDeLaMontre() async throws {
        try await configure()
        pairAll()
        _ = try await model.shortcuts.run([order(bar, on)])
        let report = try #require(phone.reports.last)
        var late = config
        late.devices[0].state = ["power": false]
        late.date = 2
        try await configure(late)
        #expect(isOn(bar), "l'iPhone n'avait pas encore reçu le compte rendu")
        (late.acknowledged, late.date) = (report.date, 3)
        try await configure(late)
        #expect(!isOn(bar))
    }

    // MARK: Couronne

    @Test func laCouronneNEnvoieQueLaDernièreValeur() async throws {
        try await configure()
        (phone.isReachable, phone.holds) = (true, true)
        phone.answer = { request in WatchReply(states: Dictionary(uniqueKeysWithValues: request.orders.map { ($0.device, ["power": true]) })) }
        let light = try #require(model.lights.first { $0.id == bar })
        for level in 1...60 { model.sender.setBrightness(level, of: light) }
        #expect(await eventually { phone.requests.count == 1 })
        for level in (0...59).reversed() { model.sender.setBrightness(level, of: light) }
        #expect(phone.requests.count == 1, "un seul envoi en cours")
        phone.holds = false
        #expect(await eventually { model.sender.isIdle([bar]) })
        #expect(phone.requests.map { $0.orders[0].commands.last } == [["type": "brightness", "value": 1], off], "le premier cran part aussitôt, puis la fin du geste : 0 éteint")
    }

    @Test func unAppareilAbsentNeRetientPlusLesAutres() async throws {
        try await configure()
        phone.isReachable = true
        phone.answer = { request in
            let here = request.orders.map(\.device).filter { $0 != strip }
            return WatchReply(failures: here.count < request.orders.count ? [strip: "absent"] : [:], states: Dictionary(uniqueKeysWithValues: here.map { ($0, ["power": true]) }))
        }
        let all = try #require(model.lights.first)
        #expect(all.devices.count == 3)
        model.sender.setPower(true, of: all)
        #expect(await eventually { model.sender.isIdle([bar, strip, shelf]) })
        #expect(model.sender.problem(all) == "Ruban : absent")
        model.sender.setBrightness(30, of: all)
        #expect(await eventually { phone.requests.count == 3 })
        #expect(Set(phone.requests.dropFirst().map { $0.orders.map(\.device) }) == [[bar, shelf], [strip]])
    }

    @Test func couleurEtLuminositéEnAttenteSontToutesDeuxGardées() {
        let red: JSONValue = ["type": "color", "r": 255, "g": 0, "b": 0], level: JSONValue = ["type": "brightness", "value": 5]
        #expect([red, level, ["type": "white", "kelvin": 2000]].reduce([], LightSender.replace) == [level, ["type": "white", "kelvin": 2000]])
    }

    // MARK: Siri et widgets

    func run(_ intent: some AppIntent) async throws { _ = try await AppModel.$override.withValue(model) { try await intent.perform() } }

    @Test func lesQuatreActionsPassentParLIPhone() async throws {
        try await configure()
        phone.isReachable = true
        phone.answer = { request in WatchReply(states: Dictionary(uniqueKeysWithValues: request.orders.map { ($0.device, ["power": true]) }), isAnimating: request.animation != nil) }
        let target = [LEDDeviceEntity(model.devices.device(bar)!)]
        try await run(SetLEDPowerIntent(on: false, devices: target))
        try await run(SetLEDColorIntent(color: LEDColorEntity(code: "FF0000")!, devices: target))
        try await run(SetLEDBrightnessIntent(brightness: 40, devices: target))
        let scene = try #require(LightScene.presets.first { $0.animation != nil })
        try await run(ActivateLEDSceneIntent(scene: LEDSceneEntity(scene), devices: target))
        #expect(phone.requests.compactMap { $0.orders[0].commands.last }.prefix(3) == [
            off, ["type": "color", "r": 255, "g": 0, "b": 0], ["type": "brightness", "value": 40],
        ])
        #expect(phone.requests.last?.animation == scene)
        #expect(transport.connections.isEmpty)
    }

    @Test func leWidgetDeLaMontreAgitSansIPhone() async throws {
        try await configure()
        pairAll()
        let lights = { SharedLights.load(shared) }
        #expect(lights().lights.map(\.name) == ["Tout contrôler", "Barre", "Ruban", "Étagère"])
        #expect(!lights().isOn(lights().lights[0]))
        try await run(SetLEDPowerIntent(on: true, devices: [LEDDeviceEntity(id: bar, name: "Barre")]))
        #expect(transport.hex(localBar).last == "7e 04 04 f0 00 01 ff 00 ef" && !model.bridge.isOpen(bar))
        #expect(lights().status(lights().lights[0]) == "1 sur 3 allumé")
        // Échec : le widget revient à l'état réel.
        transport.absent = [localBar]
        await #expect(throws: (any Error).self) { try await run(SetLEDPowerIntent(on: false, devices: [LEDDeviceEntity(id: bar, name: "Barre")])) }
        #expect(lights().light(bar)?.isOn == true)
    }

    @Test func lAssociationSurvitEtResteUnique() {
        model.transport.pair(bar, with: localBar)
        model.transport.pair(strip, with: localBar)
        #expect(model.transport.pairs == [strip: localBar])
        #expect(MappedTransport(FakeTransport(), defaults: defaults).pairs == [strip: localBar])
        model.transport.pair(strip, with: nil)
        #expect(model.transport.pairs.isEmpty)
    }
}
