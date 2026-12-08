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
        let store = try driverStore()
        devices = DeviceController(engine: CoreEngine(store: store), bridge: bridge, log: log, defaults: defaults)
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
        let active = devices.engine.fingerprints
        lab.checksum.kind = .custom
        for source in ["return inconnu", "return (", "null.x", "while (true) {}"] {
            lab.checksum.source = source
            await #expect(throws: (any Error).self) { try await lab.sealed() }
        }
        #expect(devices.engine.fingerprints == active)
        #expect(devices.engine.problems.isEmpty)
    }

    @Test func leFuzzerEnvoieLePlanPuisLaTrameDeBase() async {
        lab.fuzz.initFrames = "aa bb\n"
        lab.fuzz.initDelayMs = 20
        lab.fuzz.indices = [1]
        lab.fuzz.first.mode = .list
        lab.fuzz.first.values = "10 20"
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

    @Test func lesTramesÉpingléesSontConservéesMêmeAnciennes() async throws {
        var checksum = ChecksumSettings(kind: .xor)
        lab.tokens = [.byte(1), .variable(.r), .checksum(checksum)]
        lab.pin(named: "Essai")
        #expect(reloaded().pinned == lab.pinned)
        // Format d'avant le constructeur : checksum ajouté à la fin, ou à la place d'un octet.
        struct Old: Encodable { var id = UUID(), name = "Ancienne", hex = "01 02 03 ef"; var checksum: ChecksumSettings }
        var old = [Old(checksum: ChecksumSettings()), Old(checksum: checksum)]
        checksum.at = 2
        old.append(Old(checksum: checksum))
        defaults.set(try JSONEncoder().encode(old), forKey: "pinned")
        let lab = reloaded()
        var frames: [String] = []
        for frame in lab.pinned {
            lab.tokens = frame.tokens
            frames.append(try await lab.frame().hex)
        }
        #expect(frames == ["01 02 03 ef", "01 02 03 ef ef", "01 02 03 ef"])
        #expect(lab.pinned.last?.tokens.text == "01 02 Σ EF")
    }

    func reloaded() -> LabModel {
        LabModel(devices: devices, lighting: LightingController(devices: devices, defaults: defaults), log: LogStore(), defaults: defaults)
    }

    // MARK: Comparaison

    @Test func seulsLesOctetsDifférentsRessortent() {
        #expect(FrameDiff.changes([[1, 2, 3]]).isEmpty)
        #expect(FrameDiff.changes([[1, 2, 3], [1, 9, 3]]) == [1])
        #expect(FrameDiff.changes([[1, 2, 3], [1, 2, 3], [1, 2, 4, 5]]) == [2, 3], "un octet en plus est une différence")
        for number in 0..<4 { lab.compare(.init(id: number, date: .now, kind: .rx, text: "01 0\(number)")) }
        #expect(lab.compared.map(\.id) == [1, 2, 3] && lab.changes == [1], "3 trames au plus")
        lab.compare(lab.compared[0])
        #expect(lab.compared.map(\.id) == [2, 3])
    }

    // MARK: Constructeur

    @Test func lesCurseursPartentEnDirectPasLesBlocs() async {
        lab.tokens = [.byte(1), .variable(.r), .variable(.seq), .checksum(ChecksumSettings(kind: .sum)), .byte(0xef)]
        lab.values.r = 10
        #expect(await eventually { lab.preview.hex == "01 0a 00 0b ef" })
        #expect(frames.isEmpty, "rien ne part sans l'envoi en direct")
        lab.isLive = true
        #expect(await eventually { frames == ["01 0a 00 0b ef"] })
        for red in 20...60 { lab.values.r = Double(red) }
        #expect(await eventually { frames.last?.hasPrefix("01 3c") == true })
        #expect(frames.count < 6, "seule la dernière valeur compte")
        let count = frames.count
        lab.blocks.removeFirst()
        #expect(await eventually { lab.preview.first == 60 })
        try? await Task.sleep(for: .milliseconds(80))
        #expect(frames.count == count, "une trame à moitié composée ne part pas")
        lab.tokens = [.checksum(ChecksumSettings(kind: .sum))]
        #expect(await eventually { lab.previewProblem != nil })
    }

    @Test func laTrameConstruitePasseAuFuzzerAvecSonChecksum() async {
        lab.tokens = [.byte(1), .variable(.g), .checksum(ChecksumSettings(kind: .sum)), .byte(0xef)]
        await lab.fuzzBuilt()
        #expect(lab.page == .fuzz && lab.hex == "01 00 01 ef" && lab.checksum.at == 2)
        lab.fuzz.indices = [1]
        lab.fuzz.first = FuzzValues(mode: .list, values: "05")
        await lab.start()
        #expect(await eventually { lab.phase == .idle })
        #expect(frames == ["01 05 06 ef", "01 00 01 ef"])
    }

    // MARK: Fuzzer à deux octets et sessions

    @Test func plages() {
        #expect(FuzzValues(mode: .list, values: "00 10-12, ff").count == 5)
        #expect(FuzzValues(mode: .list, values: "00-ff 10").count == 256)
        for bad in ["", "zz", "12-10", "1-2-3", "10-"] { #expect(FuzzValues(mode: .list, values: bad).ranges == nil, "\(bad)") }
    }

    @Test func deuxOctetsPuisSessionEtPilote() async throws {
        lab.fuzz.isPaired = true
        lab.fuzz.indices = [0, 2]
        lab.fuzz.first = FuzzValues(mode: .list, values: "a0-a1")
        lab.fuzz.second = FuzzValues(mode: .list, values: "07 09")
        #expect(lab.fuzz.isComplete && lab.fuzz.frameCount == 5)
        await lab.start()
        #expect(await eventually { lab.phase == .idle })
        #expect(frames == ["a0 02 07", "a0 02 09", "a1 02 07", "a1 02 09", "01 02 03"])

        // La bonne trame est l'avant-dernier essai, pas le dernier.
        func mark(_ category: Reaction.Category, _ step: Int, _ note: String = "") throws {
            let id = try #require(lab.mark()), index = try #require(lab.reactions.firstIndex { $0.id == id })
            lab.reactions[index].category = category
            lab.reactions[index].chosen = step
            lab.reactions[index].note = note
        }
        try mark(.on, 1)
        try mark(.off, 2)
        try mark(.effect, 3, "Arc")
        try mark(.effect, 4, "Pluie")
        try mark(.clock, 4)
        let saved = reloaded()
        #expect(saved.sessions.count == 1 && saved.sessions[0].reactions == lab.reactions)
        lab.newSession()
        #expect(lab.reactions.isEmpty && lab.sessions[0].reactions.count == 5, "vider l'écran garde la session")
        lab.load(lab.sessions[0])
        #expect(lab.fuzz.isPaired && lab.reactions.count == 5)

        lab.exportDriver = nil
        lab.export(lab.sessionItems)
        #expect(lab.exports.count == 4, "l'horloge demande du code")
        try await lab.saveDriver()
        let id = try #require(lab.exportDriver)
        #expect(devices.driver(id)?.effects.map(\.name) == ["Arc", "Pluie"])
        #expect(try hex(id, ["type": "power", "on": false]) == ["a0 02 09"])
        #expect(try hex(id, ["type": "effect", "id": 7]) == ["a1 02 07"])
    }

    func hex(_ driver: String, _ command: JSONValue) throws -> [String] {
        try devices.engine.encode(driver: driver, state: nil, command: command).writes.map(\.bytes.hex)
    }

    // MARK: Export

    @Test func unAppareilInconnuDevientUnPiloteEtUneLampe() async throws {
        let lamp = Discovery(id: UUID(), name: "LampX0042", rssi: -40, serviceUUIDs: ["FFFF"])
        transport.onEvent?(.discovered(lamp))
        lab.open(lamp.id)
        lab.characteristic = "FF01"
        lab.tokens = [.byte(0x56), .variable(.r), .variable(.g), .variable(.b), .byte(0xaa)]
        lab.export([ExportItem("Formule", lab.tokens)])
        #expect(lab.page == .export && lab.exports[0].function == .color)
        try await lab.saveDriver()
        let file = try #require(devices.engine.library.first { $0.id == lab.exportDriver })
        #expect(file.name == "LampX0042" && file.keywords == ["LampX"])
        #expect(file.ble.service == "FFFF" && file.ble.write == "FF01" && file.ble.notify == "FF02")
        #expect(try DriverFile.read(file.json()) == file, "partageable")
        #expect(devices.engine.match(lamp)?.driverId == file.id)
        #expect(await eventually { bridge.links[lamp.id] == .ready })
        try devices.send(["type": "color", "r": 1, "g": 2, "b": 3], to: lamp.id)
        #expect(await eventually { transport.hex(lamp.id) == ["56 01 02 03 aa"] })
    }

    @Test func uneFonctionDUnPiloteIntégréSeRemplacePuisSeRétablit() async throws {
        let color: JSONValue = ["type": "color", "r": 1, "g": 2, "b": 3], on: JSONValue = ["type": "power", "on": true]
        let original = try hex("magic-light-bar", on)
        #expect(lab.exportDriver == "magic-light-bar", "celui de l'appareil étudié")
        lab.export([ExportItem("A", [.variable(.r), .variable(.g), .variable(.b)])])
        try await lab.saveDriver()
        #expect(try hex("magic-light-bar", color) == ["01 02 03"])
        #expect(try hex("magic-light-bar", on) == original)
        try devices.engine.resetBuiltins()
        #expect(try hex("magic-light-bar", color) != ["01 02 03"])
    }

    @Test func exportsRefusés() async throws {
        let fixed: [FrameToken] = [.byte(1)]
        for (items, reason) in [
            ([ExportItem("A", fixed)], "fonction"), ([ExportItem("A", fixed, function: .color)], "R, G et B"),
            ([ExportItem("A", fixed, function: .powerOn), ExportItem("B", [.byte(2)], function: .powerOn)], "Deux trames"),
            ([ExportItem("A", fixed, function: .powerOn)], "ON et OFF"),
        ] {
            lab.exportDriver = nil
            lab.exports = items
            let error = await #expect(throws: (any Error).self) { try await lab.saveDriver() }
            #expect(error?.localizedDescription.contains(reason) == true, "\(reason)")
            #expect(lab.exports == items, "rien n'est perdu")
        }
        #expect(devices.engine.library.allSatisfy { devices.engine.isBuiltin($0.id) })
    }
}
