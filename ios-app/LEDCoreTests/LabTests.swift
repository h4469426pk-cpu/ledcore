import Foundation
import Testing
@testable import LEDCore

struct LabTests {
    let transport = FakeTransport()
    let bridge: BLEBridge
    let devices: DeviceController
    let lab: LabModel
    let bar = UUID()
    let defaults = temporaryDefaults()

    init() throws {
        let log = LogStore()
        bridge = BLEBridge(transport: transport, log: log, timeout: .milliseconds(200)) { _ in await Task.yield() }
        let store = try BundleStore(directory: temporaryDirectory(), embedded: embeddedBundle())
        devices = DeviceController(engine: CoreEngine(store: store, host: .inert), bridge: bridge, log: log, defaults: defaults)
        lab = LabModel(devices: devices, lighting: LightingController(devices: devices, defaults: defaults), log: log, defaults: defaults)
        bridge.start()
        devices.add(Discovery(id: bar, name: "Barre", rssi: -40, serviceUUIDs: []), driverID: "magic-light-bar")
        lab.open(bar)
        lab.hex = "01 02 03"
        lab.fuzz.delayMs = 20
    }

    /// Sans la mise à l'heure envoyée à la connexion.
    var frames: [String] { transport.hex(bar).filter { !$0.hasPrefix("7e 07 83") } }

    @Test func lectureHexadécimale() {
        #expect([UInt8](hex: "7e07ef") == [0x7e, 0x07, 0xef])
        #expect([UInt8](hex: "0x7E, 0x07:ef\n") == [0x7e, 0x07, 0xef])
        for bad in ["", "7", "7e 0", "zz", "+1"] { #expect([UInt8](hex: bad) == nil, "\(bad)") }
    }

    @Test(arguments: [
        (ChecksumSettings.Kind.none, "01 02 03"), (.sum, "01 02 03 06"), (.xor, "01 02 03 00"), (.crc8, "01 02 03 48"), (.custom, "01 02 03 06"),
    ])
    func checksums(_ kind: ChecksumSettings.Kind, _ expected: String) async throws {
        lab.checksum.kind = kind
        #expect(try await lab.sealed().hex == expected)
    }

    @Test func unScriptFautifNeTouchePasAuCœur() async {
        let data = (try! embeddedBundle()) + Data("\n// v2\n".utf8)
        try? await devices.engine.install(data, manifest: manifest(data))
        let active = devices.engine.activeSHA256
        lab.checksum.kind = .custom
        for source in ["return inconnu", "return (", "null.x", "while (true) {}"] {
            lab.checksum.source = source
            await #expect(throws: (any Error).self) { try await lab.sealed() }
        }
        #expect(devices.engine.activeSHA256 == active)
        #expect(devices.engine.lastProblem == nil)
    }

    @Test func leFuzzerEnvoieLePlanPuisLaTrameDeBase() async {
        lab.fuzz.initFrames = "aa bb\n"
        lab.fuzz.initDelayMs = 20
        lab.fuzz.indices = [1]
        lab.fuzz.mode = .list
        lab.fuzz.values = "10 20"
        await lab.start()
        #expect(await eventually { lab.phase == .idle })
        #expect(frames == ["aa bb", "01 10 03", "01 20 03", "01 02 03"])
        #expect(lab.stepsSent == 4)
    }

    @Test func lArrêtDUrgenceCoupeNetEtRétablitLaBase() async {
        lab.fuzz.indices = [0]
        await lab.start()
        #expect(lab.plan.count == 257)
        #expect(await eventually { lab.stepsSent >= 3 })
        lab.stop()
        #expect(await eventually { lab.phase == .idle })
        let count = frames.count
        #expect(count < 50 && frames.last == "01 02 03")
        try? await Task.sleep(for: .milliseconds(100))
        #expect(frames.count == count, "plus rien ne part")
    }

    @Test func marquerFigeLaTrameEtMetEnPause() async throws {
        lab.fuzz.indices = [2]
        await lab.start()
        #expect(await eventually { lab.stepsSent >= 4 })
        let id = try #require(lab.mark())
        let reaction = try #require(lab.reactions.first { $0.id == id })
        #expect(reaction.recent.first?.frame == frames.last)
        #expect(reaction.recent.count >= 4)
        try? await Task.sleep(for: .milliseconds(80))
        let count = frames.count
        try? await Task.sleep(for: .milliseconds(80))
        #expect(frames.count == count)
        lab.togglePause()
        #expect(await eventually { frames.count > count })
        lab.stop()
        #expect(await eventually { lab.phase == .idle })
        let json = try JSONEncoder().encode(lab.report())
        #expect(try JSONDecoder().decode(JSONValue.self, from: json)["reactions"] != nil)
    }

    @Test func unDécrochageEstConsigné() async {
        lab.fuzz.indices = [2]
        await lab.start()
        #expect(await eventually { lab.stepsSent >= 2 })
        transport.acceptsConnections = false
        transport.disconnect(bar)
        #expect(await eventually { lab.phase == .idle })
        #expect(lab.reactions.count == 1)
    }

    @Test func unAppareilSansPilotePeutÊtreExploré() async {
        let unknown = UUID()
        lab.open(unknown)
        #expect(lab.link == .ready)
        #expect(lab.writeChannel == nil)
        lab.characteristic = "FF01"
        await lab.send()
        #expect(transport.writes.last?.characteristic == "FF01")
        #expect(transport.writes.last?.withResponse == true)
        bridge.subscribe(unknown, characteristic: "FF02", enabled: true)
        #expect(bridge.subscriptions[unknown] == ["FF02"])
        bridge.refreshRSSI()
        #expect(bridge.metrics[unknown]?.rssi == -50)
        lab.close()
        #expect(transport.disconnections == [unknown])
        #expect(bridge.links[bar] == .ready, "l'appareil enregistré reste connecté")
    }

    @Test func lesTramesÉpingléesSontConservées() {
        lab.checksum.kind = .xor
        lab.pin(named: "Essai")
        let reloaded = LabModel(devices: devices, lighting: LightingController(devices: devices, defaults: defaults), log: LogStore(), defaults: defaults)
        #expect(reloaded.pinned == lab.pinned)
        reloaded.load(lab.pinned[0])
        #expect(reloaded.hex == "01 02 03" && reloaded.checksum.kind == .xor)
    }
}
