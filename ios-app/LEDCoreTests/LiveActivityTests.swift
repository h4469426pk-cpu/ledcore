import Foundation
import Testing
@testable import LEDCore

private final class FakeHost: LiveActivityHost {
    var isAllowed = true
    var alive: [String: LiveActivityManager.Status] = [:]
    var shown: [ActivityState] = []
    var started = 0
    var ends: [Date?] = []

    func status(_ id: String) -> LiveActivityManager.Status { alive[id] ?? .gone }
    func start(_ state: ActivityState) throws -> String {
        started += 1
        alive["\(started)"] = .active
        shown.append(state)
        return "\(started)"
    }
    func update(_ id: String, _ state: ActivityState) async { shown.append(state) }
    func end(_ id: String, _ state: ActivityState, until date: Date?) async {
        alive[id] = date == nil ? nil : .ended
        ends.append(date)
    }
    func clear(except id: String?) async { alive = alive.filter { $0.key == id } }
}

struct LiveActivityTests {
    private let host = FakeHost()
    let transport = FakeTransport()
    let shared = temporaryDefaults(), defaults = temporaryDefaults()
    let model: AppModel
    let bar = UUID(), strip = UUID()

    init() throws {
        defaults.set(try JSONEncoder().encode([
            SavedDevice(id: bar, name: "Barre", driverID: "magic-light-bar"), SavedDevice(id: strip, name: "Ruban", driverID: "zengge-lednetwf"),
        ]), forKey: "devices")
        model = AppModel(transport: transport, store: try driverStore(), defaults: defaults, shared: shared, activities: host, shortcutTimeout: .seconds(3))
    }
    var activity: LiveActivityManager { model.activity }

    func power(_ on: Bool) async throws {
        _ = try await AppModel.$override.withValue(model) { try await SetLEDPowerIntent(on: on).perform() }
    }
    func brightness(_ value: Int, step: Int? = nil) async throws {
        let intent = SetLEDBrightnessIntent(brightness: value, step: step, devices: [LEDDeviceEntity(id: bar, name: "")])
        _ = try await AppModel.$override.withValue(model) { try await intent.perform() }
    }
    /// Activée à la main, puis un cycle complet : il ne reste que l'automatisme.
    func enable() async throws {
        activity.settings.isEnabled = true
        try await power(true)
        try await power(false)
        #expect(!activity.isRunning)
    }

    // MARK: Cycle de vie

    @Test func désactivéeAuDépart() async throws {
        try await power(true)
        #expect(host.started == 0 && !activity.settings.isEnabled)
    }

    @Test func démarrageÀLaMainLEDÉteintes() async throws {
        activity.settings.isEnabled = true
        await activity.flush()
        #expect(activity.isRunning, "tout de suite, même LED éteintes")
        activity.settings.isEnabled = false
        #expect(await eventually { !activity.isRunning })
        #expect(host.ends == [nil])
    }

    @Test func suitLesLED() async throws {
        try await enable()
        try await power(true)
        #expect(activity.isRunning && host.started == 2 && host.shown.last?.main?.isOn == true)
        activity.settings.closeDelay = 5
        try await power(false)
        #expect(!activity.isRunning && host.shown.last?.main?.isOn == false)
        let end = try #require(host.ends.last ?? nil)
        #expect(abs(end.timeIntervalSinceNow - 300) < 10)
        try await power(true)
        #expect(host.alive == ["3": .active], "l'ancienne, encore affichée, laisse la place")
    }

    @Test func balayéeElleAttendUnNouveauCycle() async throws {
        try await enable()
        try await power(true)
        host.alive = [:]
        try await brightness(50)
        #expect(!activity.isRunning && host.started == 2)
        try await power(false)
        try await power(true)
        #expect(activity.isRunning && host.started == 3)
        host.alive = [:]
        await activity.flush()
        activity.restart()
        await activity.flush()
        #expect(activity.isRunning && host.started == 4, "ou un démarrage à la main")
    }

    @Test func arrêtéeParIOSElleRepart() async throws {
        try await enable()
        try await power(true)
        host.alive = ["2": .ended]
        await activity.flush()
        #expect(host.alive == ["3": .active])
    }

    @Test func retrouvéeAprèsFermetureDeLApp() async throws {
        try await enable()
        try await power(true)
        let next = AppModel(transport: FakeTransport(), store: try driverStore(), defaults: defaults, shared: shared, activities: host)
        #expect(next.activity.isRunning && next.activity.settings.isEnabled)
        await next.activity.flush()
        #expect(host.started == 2, "pas de doublon")
    }

    @Test func sansAutomatismeElleReste() async throws {
        activity.settings.isAutomatic = false
        activity.settings.isEnabled = true
        try await power(true)
        try await power(false)
        #expect(activity.isRunning && host.started == 1 && host.shown.last?.main?.isOn == false)
    }

    // MARK: Réaction immédiate

    @Test func deuxTouchersRapprochésComptentDeux() async throws {
        activity.settings.main = bar
        activity.settings.isEnabled = true
        try await power(true)
        transport.absent = [bar]
        #expect(host.shown.last?.main?.brightness == 100)
        async let one: Void = brightness(80, step: -20)
        #expect(await eventually { host.shown.last?.main?.brightness == 80 }, "avant toute réponse de la barre")
        // Parti avant que l'écran change : même valeur affichée que le premier.
        async let two: Void = brightness(80, step: -20)
        #expect(await eventually { host.shown.last?.main?.brightness == 60 })
        transport.absent = []
        transport.onEvent?(.connected(bar, transport.services))
        _ = try await (one, two)
        let levels = transport.hex(bar).filter { $0.hasPrefix("7e 04 01") }
        #expect(levels == ["7e 04 01 50 01 ff ff 00 ef", "7e 04 01 3c 01 ff ff 00 ef"], "dans l'ordre")
        #expect(host.shown.last?.main?.brightness == 60 && model.shortcuts.expected.isEmpty)
    }

    @Test func unÉchecRemetLaVraieValeur() async throws {
        activity.settings.main = bar
        activity.settings.isEnabled = true
        try await power(true)
        transport.absent = [bar]
        await #expect(throws: ShortcutFailure.self) { try await brightness(80) }
        #expect(host.shown.contains { $0.main?.brightness == 80 } && host.shown.last?.main?.brightness == 100)
    }

    @Test func paliers() {
        #expect([100, 30, 20, 1].map { $0.stepped(-20) } == [80, 10, 1, 1])
        #expect([1, 20, 90, 100].map { $0.stepped(20) } == [20, 40, 100, 100])
    }

    // MARK: Contenu

    @Test func contenuChoisi() async throws {
        let all = try #require(model.home.groups.first?.id)
        #expect(model.activityState.main?.id == all && model.activityState.slots.map(\.id) == [bar, strip])
        activity.settings.main = strip
        activity.settings.slots = [all, strip, UUID(), bar]
        activity.settings.swatches = ["FF0000", "scene:\(LightScene.presets[1].id.uuidString)", "scene:\(UUID().uuidString)"]
        let state = model.activityState
        #expect(state.main?.id == strip && state.slots.map(\.id) == [all, bar], "ni doublon, ni élément supprimé")
        #expect(state.swatches.map(\.name) == ["Rouge", "Cinéma"])
        #expect(state.entities(state.slots[0]).map(\.id) == [strip, bar] || state.entities(state.slots[0]).map(\.id) == [bar, strip])
    }

    @Test func scèneActive() async throws {
        let cinema = ActivateLEDSceneIntent(scene: LEDSceneEntity(LightScene.presets[1]), devices: nil)
        _ = try await AppModel.$override.withValue(model) { try await cinema.perform() }
        #expect(model.activityState.main?.detail == "Cinéma" && model.activityState.main?.brightness == 15)
        try await brightness(50)
        #expect(model.activityState.main?.detail == "Allumé", "réglage changé depuis")
    }

    @Test func tientDansQuatreKo() throws {
        let long = String(repeating: "👨‍👩‍👧‍👦", count: 60)
        var ids: [UUID] = []
        for _ in 0..<20 {
            let id = UUID()
            ids.append(id)
            model.devices.add(Discovery(id: id, name: "LED", rssi: -40, serviceUUIDs: []), driverID: "magic-light-bar")
            model.devices.rename(id, to: long)
        }
        let groups = (0..<5).map { _ in LightGroup(name: long, icon: "lightbulb.led.wide.fill", members: ids) }
        groups.forEach(model.home.save)
        activity.settings.main = groups[0].id
        activity.settings.slots = groups.dropFirst().map(\.id)
        activity.settings.swatches = LightScene.presets.prefix(4).map { "scene:\($0.id.uuidString)" }
        activity.settings.style = .theme
        let state = model.activityState
        #expect(state.slots.count == 4 && state.main?.members.count == 20)
        let size = try JSONEncoder().encode(state).count
        #expect(size < 4096, "\(size) octets")
    }
}
