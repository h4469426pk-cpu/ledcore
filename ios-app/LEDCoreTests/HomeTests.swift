import Foundation
import Testing
import UIKit
@testable import LEDCore

struct HomeTests {
    let transport = FakeTransport()
    let defaults = temporaryDefaults()
    let devices: DeviceController
    let bar = UUID(), strip = UUID()

    init() throws {
        let log = LogStore()
        let bridge = BLEBridge(transport: transport, log: log, timeout: .milliseconds(200)) { _ in await Task.yield() }
        let store = try BundleStore(directory: temporaryDirectory(), embedded: embeddedBundle())
        devices = DeviceController(engine: CoreEngine(store: store, host: .inert), bridge: bridge, log: log, defaults: defaults)
        bridge.start()
        devices.add(Discovery(id: bar, name: "MELK", rssi: -40, serviceUUIDs: []), driverID: "magic-light-bar")
        devices.add(Discovery(id: strip, name: "LEDnetWF", rssi: -40, serviceUUIDs: []), driverID: "zengge-lednetwf")
    }

    // MARK: Grille

    @Test func dispositionConservée() {
        let home = HomeLayout(devices: devices, defaults: defaults)
        let all = home.groups[0]
        #expect(home.tiles.map(\.id) == [all.id, bar, strip] && home.tiles[0].isWide)
        #expect(home.members(.group(all.id)).count == 2)
        home.move(strip, to: all.id)
        home.resize(bar)
        let desk = LightGroup(name: "Bureau", icon: "lamp.desk.fill", members: [bar])
        home.save(desk)
        devices.setIcon(bar, "tv.fill")
        devices.rename(bar, to: "  Écran ")

        let reloaded = HomeLayout(devices: DeviceController(engine: devices.engine, bridge: devices.bridge, log: LogStore(), defaults: defaults), defaults: defaults)
        #expect(reloaded.tiles.map(\.id) == [strip, all.id, bar, desk.id])
        #expect(reloaded.tiles[2].isWide)
        let member = reloaded.members(.group(desk.id)).first
        #expect(member?.name == "Écran" && member?.icon == "tv.fill" && member?.hardwareName == "MELK", "renommé dans l'app seulement")
        #expect(!transport.hex(bar).contains { $0.contains("c3 89") }, "rien n'est envoyé à l'appareil")
    }

    @Test func unAppareilDissociéQuitteGrilleEtGroupes() {
        let home = HomeLayout(devices: devices, defaults: defaults)
        let group = LightGroup(name: "Bureau", icon: "lamp.desk.fill", members: [bar])
        home.save(group)
        devices.remove(bar)
        #expect(!home.tiles.contains { $0.id == bar })
        #expect(home.members(.group(group.id)).isEmpty, "un groupe vidé ne vise pas tous les appareils")
    }

    @Test func placementDesTuiles() {
        let cells = TileGrid.cells([true, false, true, false, false], columns: 2).map { [$0.row, $0.column] }
        #expect(cells == [[0, 0], [1, 0], [2, 0], [1, 1], [3, 0]], "une compacte comble le trou")
        #expect(TileGrid.columns(360) == 2 && TileGrid.columns(800) == 4)
    }

    @Test func lesIcônesExistent() {
        for icon in IconPicker.icons.map(\.symbol) + devices.engine.drivers.compactMap(\.icon) { #expect(UIImage(systemName: icon) != nil, "\(icon)") }
    }

    // MARK: Signal

    @Test func lOrdreNeChangeQuAuTri() {
        let near = UUID(), far = UUID(), late = UUID()
        func hear(_ id: UUID, _ rssi: Int) { transport.onEvent?(.discovered(Discovery(id: id, name: "LEDnetWF", rssi: rssi, serviceUUIDs: []))) }
        let board = SignalBoard(devices: devices)
        hear(far, -90)
        hear(near, -50)
        transport.onEvent?(.rssi(bar, -70))
        transport.onEvent?(.rssi(strip, -45))
        board.sort()
        #expect(board.found.map(\.id) == [near, far] && board.paired == [strip, bar])

        hear(far, -30)
        hear(late, -20)
        transport.onEvent?(.rssi(bar, -10))
        board.refresh()
        #expect(board.found.map(\.id) == [near, far, late], "les lignes restent en place, un nouveau s'ajoute à la fin")
        #expect(board.found[1].rssi == -30 && board.signals[bar] == -10, "les valeurs suivent")
        #expect(board.paired == [strip, bar])
        board.sort()
        #expect(board.found.map(\.id) == [late, far, near] && board.paired == [bar, strip])
    }

    // MARK: Horaires

    func table(_ slots: [[UInt8]]) -> [UInt8] {
        let empty: [UInt8] = [0x0f] + Array(repeating: 0, count: 13)
        let payload: [UInt8] = [0x0f, 0x22] + (slots + Array(repeating: empty, count: 6 - slots.count)).flatMap(\.self) + [0, 0]
        return [4, 1, 0x80, 0, 0, 0, 0, 0x0a] + Array(#"{"code":0,"payload":"\#(payload.map { String(format: "%02X", $0) }.joined())"}"#.utf8)
    }
    func clock(_ id: UUID) -> DeviceClock { DeviceClock(devices.device(id)?.state) }

    @Test func horairesDuRuban() async throws {
        let device = try #require(devices.device(strip))
        let schedule = DeviceSchedule(hour: 7, minute: 30, days: 0x1f, action: .init(kind: "on"))
        #expect(clock(strip).schedules == nil)
        #expect(devices.store(schedule, on: [device])?.contains("pas encore lus") == true)

        let off: [UInt8] = [0xf0, 0, 0, 0, 0x12, 5, 0, 0x56, 0, 0, 0, 0, 0, 0x0f]
        transport.onEvent?(.received(strip, characteristic: "FF02", table([off])))
        let read = try #require(clock(strip).schedules?.first)
        #expect(read.time == "18:05" && read.days == 0b0101011 && read.action.kind == "off" && clock(strip).confirmed)

        #expect(devices.store(schedule, on: [device]) == nil)
        #expect(clock(strip).schedules?.count == 2 && !clock(strip).confirmed)
        #expect(await eventually { transport.hex(strip).contains { $0.contains("58 59 0b 21 f0 00 00 00 12 05 00 56 00 00 00 00 00 0f f0 00 00 00 07 1e 00 3e") } })
    }

    @Test func horaireEtHeurePourToutUnGroupe() async {
        transport.onEvent?(.received(strip, characteristic: "FF02", table([])))
        #expect(devices.store(DeviceSchedule(hour: 23, minute: 0, days: 0x7f, action: .init(kind: "off")), on: devices.devices) == nil)
        #expect(clock(bar).schedules?.map(\.time) == ["23:00"] && clock(strip).schedules?.map(\.time) == ["23:00"])
        #expect(await eventually { transport.hex(bar).contains("7e 00 82 17 00 00 01 ff ef") })
        #expect(devices.syncClocks(devices.devices) == nil)
        #expect(clock(bar).setAt != nil && clock(strip).setAt != nil)
    }
}
