import Foundation
import Testing
import UIKit
@testable import LEDCore

struct HomeTests {
    let transport = FakeTransport()
    let defaults = temporaryDefaults()
    let devices: DeviceController
    let log = LogStore()
    let bar = UUID(), strip = UUID()

    init() throws {
        let bridge = BLEBridge(transport: transport, log: log, timeout: .milliseconds(200)) { _ in await Task.yield() }
        let store = try driverStore()
        devices = DeviceController(engine: CoreEngine(store: store), bridge: bridge, log: log, defaults: defaults)
        bridge.start()
        devices.add(Discovery(id: bar, name: "MELK", rssi: -40, serviceUUIDs: []), driverID: "magic-light-bar")
        devices.add(Discovery(id: strip, name: "LEDnetWF", rssi: -40, serviceUUIDs: []), driverID: "zengge-lednetwf")
    }

    // MARK: Étalonnage des couleurs

    @Test func étalonnageDesCouleurs() async throws {
        #expect(await eventually { devices.device(bar)?.state != nil }, "connectée")
        var calibration = ColorCalibration()
        calibration.white = RGBColor(r: 50, g: 100, b: 0)
        devices.setCalibration(bar, calibration)
        let writes = try devices.send(["type": "color", "r": 200, "g": 100, "b": 50], to: bar)
        #expect(writes.last?.bytes == [0x7e, 0x00, 0x05, 0x03, 100, 100, 0, 0x00, 0xef], "trame corrigée")
        #expect(LightState(devices.device(bar)?.state).rgb == RGBColor(r: 200, g: 100, b: 50), "couleur affichée intacte")
        devices.setCalibration(bar, nil)
        #expect(devices.device(bar)?.calibration == nil)
        #expect(try devices.send(["type": "color", "r": 200, "g": 100, "b": 50], to: bar).last?.bytes[4...6] == [200, 100, 50])
    }

    @Test func ancienÉtalonnageRelu() throws {
        let old = try JSONDecoder().decode(ColorCalibration.self, from: Data(#"{"r":50,"g":100,"b":0}"#.utf8))
        #expect(old.white == RGBColor(r: 50, g: 100, b: 0) && old.red == ColorCalibration.neutral.red)
        let saved = try JSONEncoder().encode(old)
        #expect(try JSONDecoder().decode(ColorCalibration.self, from: saved) == old)
    }

    @Test func étalonnageParLaCaméra() {
        // Lampe plus bleue que la référence : le bleu baisse, le canal le plus fort reste à 100 %.
        let white = ColorCalibration.neutral.matching(.white, target: RGBColor(r: 250, g: 240, b: 200), measured: RGBColor(r: 200, g: 220, b: 250))
        #expect(white.white == RGBColor(r: 100, g: 87, b: 64) && white.red == ColorCalibration.neutral.red)
        // Rouge qui manque de bleu : un canal éteint ne peut qu'être ajouté.
        let red = ColorCalibration.neutral.matching(.red, target: RGBColor(r: 255, g: 0, b: 51), measured: RGBColor(r: 255, g: 51, b: 0))
        #expect(red.red == RGBColor(r: 100, g: 0, b: 20))
        // Même teinte, autre exposition : rien ne change.
        #expect(ColorCalibration.neutral.matching(.white, target: .white, measured: RGBColor(r: 120, g: 120, b: 120)) == .neutral)
    }

    // MARK: Grille

    @Test func dispositionConservée() {
        let home = HomeLayout(devices: devices, defaults: defaults)
        let all = home.groups[0]
        #expect(HomeLayout(devices: devices, defaults: defaults).groups == [all], "même identifiant au lancement suivant")
        #expect(home.tiles.map(\.id) == [all.id, bar, strip] && home.tiles.map(\.size) == ["4×1", "2×1", "2×1"])
        #expect(home.members(.group(all.id)).count == 2)
        home.move(strip, to: 0)
        home.resize(bar, colSpan: 3, rowSpan: 2)
        home.resize(all.id, colSpan: 9, rowSpan: 0)
        let desk = LightGroup(name: "Bureau", icon: "lamp.desk.fill", members: [bar])
        home.save(desk)
        devices.setIcon(bar, "tv.fill")
        devices.rename(bar, to: "  Écran ")

        let reloaded = HomeLayout(devices: DeviceController(engine: devices.engine, bridge: devices.bridge, log: LogStore(), defaults: defaults), defaults: defaults)
        #expect(reloaded.tiles.map(\.id) == [strip, desk.id, bar, all.id], "dans l'ordre visible : le nouveau groupe comble la première ligne")
        #expect(reloaded.tiles.map(\.size) == ["2×1", "2×1", "3×2", "4×1"], "bornées de 1×1 à 4×2")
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

    @Test func lAncienneDispositionEstReprise() throws {
        let group = UUID()
        defaults.set(Data(#"{"groups":[{"id":"\#(group)","name":"Salon","icon":"sofa.fill"}],"tiles":[{"id":"\#(strip)","isWide":false},{"id":"\#(group)","isWide":true}]}"#.utf8), forKey: "home")
        let home = HomeLayout(devices: devices, defaults: defaults)
        #expect(home.groups.map(\.name) == ["Salon"])
        #expect(home.tiles.map(\.id) == [strip, bar, group] && home.tiles.map(\.size) == ["2×1", "2×1", "4×1"])
    }

    func tiles(_ sizes: [(Int, Int)]) -> [HomeLayout.Tile] { sizes.map { .init(id: UUID(), colSpan: $0.0, rowSpan: $0.1) } }

    @Test func placementDesTuiles() {
        let cells = TileGrid.cells(tiles([(3, 2), (2, 1), (1, 1), (1, 1), (4, 1), (2, 1)])).map { [$0.row, $0.column] }
        #expect(cells == [[0, 0], [2, 0], [0, 3], [1, 3], [3, 0], [2, 2]], "les petites comblent les trous")

        let sizes = (1...4).flatMap { column in (1...2).map { (column, $0) } }
        for _ in 0..<50 {
            let tiles = tiles((0..<12).map { _ in sizes.randomElement()! }), grid = TileGrid(width: 370)
            let frames = Array(grid.frames(tiles).values)
            #expect(frames.allSatisfy { $0.minX >= 0 && $0.maxX <= 370.01 })
            for (index, frame) in frames.enumerated() { #expect(!frames.dropFirst(index + 1).contains { $0.insetBy(dx: 1, dy: 1).intersects(frame) }) }
        }
    }

    @Test func lOrdreSuitCeQuOnVoit() {
        let mixed = tiles([(2, 1), (4, 1), (2, 1)]), sorted = TileGrid.inReadingOrder(mixed)
        #expect(sorted == [mixed[0], mixed[2], mixed[1]])
        #expect(TileGrid(width: 364).frames(sorted) == TileGrid(width: 364).frames(mixed))
    }

    @Test func nomsDesCouleurs() {
        for preset in LEDColorEntity.presets where !preset.id.hasPrefix("white") { #expect(preset.preview.name == preset.name) }
        #expect(RGBColor.white.name == "Blanc")
    }

    @Test func laTuileVaAuPlusPrèsDuDoigt() {
        let tiles = tiles([(4, 1), (2, 1), (2, 1), (1, 1)]), grid = TileGrid(width: 364) // cases de 82, pas de 94
        #expect(grid.destination(tiles, from: 1, translation: .zero) == 1)
        #expect(grid.destination(tiles, from: 1, translation: CGSize(width: 60, height: 5)) == 1, "moins d'à mi-chemin")
        #expect(grid.destination(tiles, from: 1, translation: CGSize(width: 130, height: 5)) == 2)
        #expect(grid.destination(tiles, from: 2, translation: CGSize(width: -188, height: -94)) == 0)
        #expect(grid.destination(tiles, from: 0, translation: CGSize(width: 0, height: 900)) == 3, "au-delà de la grille : à la fin")
        #expect(grid.destination(tiles, from: 3, translation: CGSize(width: 140, height: -180)) == 0, "petite tuile au milieu d'une large")
    }

    // MARK: Actions rapides

    @Test func couleurRapideEtFavoris() async {
        let lighting = LightingController(devices: devices, defaults: defaults)
        lighting.quick(["type": "color", "r": 255, "g": 0, "b": 0], on: [bar])
        let state = LightState(devices.device(bar)?.state)
        #expect(state.isOn && state.rgb == RGBColor(r: 255, g: 0, b: 0))
        let other = LightState(devices.device(strip)?.state)
        #expect(!other.isOn, "seulement la tuile visée")

        let color = RGBColor(r: 18, g: 52, b: 86)
        lighting.toggleFavorite(color)
        #expect(LightingController(devices: devices, defaults: defaults).favorites == [color])
        lighting.toggleFavorite(color)
        #expect(LightingController(devices: devices, defaults: defaults).favorites.isEmpty)
    }

    @Test func uneDéconnexionVoulueDure() throws {
        devices.disconnect(strip)
        devices.connectAll()
        #expect(devices.bridge.links[strip] == .disconnected && devices.bridge.links[bar] == .ready)
        devices.connect(try #require(devices.device(strip)))
        #expect(devices.bridge.links[strip] == .ready)
    }

    #if os(iOS)
    @Test func lesIcônesExistent() {
        for icon in IconPicker.icons.map(\.symbol) + devices.engine.drivers.compactMap(\.icon) { #expect(UIImage(systemName: icon) != nil, "\(icon)") }
    }
    #endif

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

    @Test func unHorairePasséEstEffacéDuRuban() async {
        let past: [UInt8] = [0xf0, 25, 10, 4, 16, 58, 0, 0, 0, 0, 0, 0, 0, 0xf0], weekly: [UInt8] = [0xf0, 0, 0, 0, 7, 0, 0, 0xfe, 0, 0, 0, 0, 0, 0xf0]
        transport.onEvent?(.received(strip, characteristic: "FF02", table([past, weekly])))
        #expect(clock(strip).schedules?.map(\.time) == ["07:00"])
        #expect(await eventually { transport.hex(strip).contains { $0.contains("58 59 0b 21 0f 00 00 00 00 00 00 00 00 00 00 00 00 00 f0 00 00 00 07 00 00 fe") } })
        #expect(log.entries.contains { $0.kind == .info && $0.text.contains("16:58") })
        // Le ruban le garde malgré tout : pas de nouvel essai avant la prochaine connexion.
        let tables = { transport.hex(strip).count { $0.contains("58 59 0b 21") } }
        transport.onEvent?(.received(strip, characteristic: "FF02", table([past, weekly])))
        try? await Task.sleep(for: .milliseconds(100))
        #expect(tables() == 1)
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
