import Foundation
import Testing
@testable import LEDCore

struct BLEBridgeTests {
    final class Pauses { var all: [Duration] = [] }

    let transport = FakeTransport()
    let log = LogStore()
    let pauses = Pauses()
    let bridge: BLEBridge
    let devices: DeviceController
    let bar = UUID(), strip = UUID()

    init() throws {
        let pauses = pauses
        bridge = BLEBridge(transport: transport, log: log, timeout: .milliseconds(200)) { duration in
            pauses.all.append(duration)
            await Task.yield()
        }
        let store = try BundleStore(directory: temporaryDirectory(), embedded: embeddedBundle())
        devices = DeviceController(engine: CoreEngine(store: store, host: .inert), bridge: bridge, log: log, defaults: temporaryDefaults())
    }

    func add(_ id: UUID, _ driver: String) {
        devices.add(Discovery(id: id, name: nil, rssi: -40, serviceUUIDs: []), driverID: driver)
    }

    @Test func barreEtRubanSimultanés() async throws {
        bridge.start()
        add(bar, "magic-light-bar")
        add(strip, "zengge-lednetwf")
        #expect(bridge.links[bar] == .ready)
        #expect(bridge.links[strip] == .ready)
        for id in [bar, strip] { try devices.send(["type": "color", "r": 255, "g": 0, "b": 0], to: id) }
        #expect(await eventually { transport.writes.count == 7 })

        let barFrames = transport.hex(bar)
        #expect(barFrames.first?.hasPrefix("7e 07 83") == true, "mise à l'heure envoyée en premier")
        #expect(barFrames.last == "7e 00 05 03 ff 00 00 00 ef")
        let stripFrames = transport.hex(strip)
        #expect(stripFrames.first == "00 00 80 00 00 04 05 0a 81 8a 8b 96")
        #expect(stripFrames[1].contains("0c 0d 0b 10 14"), "mise à l'heure")
        #expect(stripFrames[2].hasSuffix("11 1a 1b 0f 55") && stripFrames[3].hasSuffix("22 2a 2b 0f 86"), "relecture de l'horloge et des horaires")
        #expect(stripFrames.last == "00 04 80 00 00 08 09 0b 31 ff 00 00 00 00 0f 3f")
        #expect(transport.writes.allSatisfy { $0.withResponse == ($0.id == strip) }, "la barre n'accepte que les écritures sans réponse")
        #expect(Set(transport.writes.map(\.characteristic)) == ["FFF3", "FF01"])
        #expect(await eventually { pauses.all.contains(.milliseconds(500)) && pauses.all.contains(.milliseconds(40)) })
    }

    @Test func laFileGardeLaDernièreCouleurEtLOrdre() {
        func write(_ byte: UInt8, _ key: String?) -> CoreWrite { CoreWrite(bytes: [byte], coalesce: key) }
        var queue = WriteQueue()
        [write(1, nil), write(2, "look"), write(3, nil), write(4, "look"), write(5, "brightness")].forEach { queue.append($0) }
        #expect(queue.pending.map(\.bytes) == [[1], [3], [4], [5]])
    }

    @Test func unCurseurNEnvoiePasToutesLesValeurs() async throws {
        bridge.start()
        add(strip, "zengge-lednetwf")
        for value in 1...100 { try devices.send(["type": "brightness", "value": .number(Double(value))], to: strip) }
        #expect(await eventually { transport.hex(strip).last?.contains("31 ff ff ff") == true })
        #expect(transport.writes.count <= 6)
    }

    @Test func reconnexionExponentielle() async {
        #expect((0...7).map(BLEBridge.backoff) == [0.5, 1, 2, 4, 8, 16, 30, 30].map { .seconds($0) })
        bridge.start()
        transport.acceptsConnections = false
        add(bar, "magic-light-bar")
        #expect(await eventually { transport.connections.count >= 4 })
        #expect(Array(pauses.all.prefix(3)) == [.seconds(0.5), .seconds(1), .seconds(2)])
        transport.acceptsConnections = true
        #expect(await eventually { bridge.links[bar] == .ready })
        #expect(await eventually { transport.hex(bar).contains { $0.hasPrefix("7e 07 83") } })
    }

    @Test func bluetoothCoupéPuisRétabli() async {
        bridge.start()
        add(bar, "magic-light-bar")
        transport.onEvent?(.availability(.poweredOff))
        #expect(bridge.links[bar] == .connecting)
        #expect(throws: (any Error).self) { try devices.send(["type": "power", "on": true], to: bar) }
        transport.onEvent?(.availability(.ready))
        #expect(bridge.links[bar] == .ready)
    }

    @Test func uneÉcritureSansRéponseRelanceLaConnexion() async {
        transport.answersWrites = false
        bridge.start()
        add(bar, "magic-light-bar")
        #expect(await eventually { !transport.disconnections.isEmpty })
        transport.answersWrites = true
        #expect(await eventually { transport.connections.count >= 2 && bridge.links[bar] == .ready })
    }

    @Test func uneDéconnexionVolontaireNeSeReconnectePas() async {
        bridge.start()
        add(bar, "magic-light-bar")
        devices.remove(bar)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(transport.connections.count == 1)
        #expect(bridge.links[bar] == .disconnected)
    }

    @Test func mauvaisPilote() {
        transport.services = [GATTCharacteristic(service: "180F", uuid: "2A19", properties: ["read"])]
        bridge.start()
        add(bar, "magic-light-bar")
        guard case .failed = bridge.links[bar] else { return #expect(Bool(false), "échec explicite attendu") }
        #expect(transport.connections.count == 1)
    }

    @Test func leTypeDÉcritureSuitLaCaractéristiqueSiElleLImpose() async {
        transport.services = [GATTCharacteristic(service: "FFFF", uuid: "FF01", properties: ["writeWithoutResponse"])]
        bridge.start()
        add(strip, "zengge-lednetwf")
        #expect(await eventually { !transport.writes.isEmpty })
        #expect(transport.writes.first?.withResponse == false)
    }

    @Test func uneNotificationMetLÉtatÀJour() {
        bridge.start()
        add(strip, "zengge-lednetwf")
        let reply = [4, 1, 128, 0, 0, 42, 43, 10] + Array(#"{"code":0,"payload":"811D24610F313232FF640200305C"}"#.utf8)
        transport.onEvent?(.received(strip, characteristic: "FF02", reply))
        #expect(devices.device(strip)?.state?["power"] == false)
        #expect(devices.device(strip)?.state?["rgb"]?["b"] == 255)
    }

    @Test func uneCommandeHorsConnexionNeChangePasLÉtat() {
        add(bar, "magic-light-bar")
        #expect(throws: (any Error).self) { try devices.send(["type": "power", "on": true], to: bar) }
        #expect(devices.device(bar)?.state == nil)
    }
}
