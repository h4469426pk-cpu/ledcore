import Foundation
import Observation

nonisolated struct LightGroup: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var icon: String
    /// nil : tous les appareils, y compris ceux ajoutés plus tard.
    var members: [UUID]?
}

nonisolated enum HomeTarget: Hashable, Sendable {
    case device(UUID), group(UUID)
    var id: UUID { switch self { case .device(let id), .group(let id): id } }
}

/// Disposition de l'écran Pilotage : groupes, ordre et taille des tuiles, gardés sur l'iPhone.
@Observable
final class HomeLayout {
    nonisolated struct Tile: Codable, Equatable, Identifiable, Sendable {
        var id: UUID
        var colSpan = 2
        var rowSpan = 1
    }
    private nonisolated struct Saved: Codable {
        var groups: [LightGroup]
        var tiles: [Tile]
    }

    private(set) var groups: [LightGroup]
    private var saved: [Tile]

    @ObservationIgnored private let devices: DeviceController
    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "home"

    init(devices: DeviceController, defaults: UserDefaults = .standard) {
        self.devices = devices
        self.defaults = defaults
        if let layout = defaults.data(forKey: Self.key).flatMap({ try? JSONDecoder().decode(Saved.self, from: $0) }) {
            groups = layout.groups
            saved = layout.tiles
        } else {
            let all = LightGroup(name: "Tout contrôler", icon: "lightbulb.2.fill", members: nil)
            groups = [all]
            saved = [Tile(id: all.id, colSpan: 4)]
            // Widgets et raccourcis retiennent cet identifiant : il doit survivre à la fermeture de l'app.
            change { _ in }
        }
    }

    /// Les appareils appairés depuis arrivent à la fin, les dissociés disparaissent.
    var tiles: [Tile] {
        let known = groups.map(\.id) + devices.devices.map(\.id)
        let kept = saved.filter { known.contains($0.id) }
        return TileGrid.inReadingOrder(kept + known.filter { id in !kept.contains { $0.id == id } }.map { Tile(id: $0) })
    }

    func group(_ id: UUID) -> LightGroup? { groups.first { $0.id == id } }

    func target(_ id: UUID) -> HomeTarget { group(id) == nil ? .device(id) : .group(id) }

    func members(_ target: HomeTarget) -> [SavedDevice] {
        switch target {
        case .device(let id): return devices.devices.filter { $0.id == id }
        case .group(let id):
            guard let group = group(id) else { return [] }
            return group.members.map { ids in devices.devices.filter { ids.contains($0.id) } } ?? devices.devices
        }
    }

    func resize(_ id: UUID, colSpan: Int, rowSpan: Int) {
        change { tiles in
            guard let index = tiles.firstIndex(where: { $0.id == id }) else { return }
            tiles[index] = Tile(id: id, colSpan: colSpan, rowSpan: rowSpan).clamped
        }
    }

    func move(_ id: UUID, to index: Int) {
        change { tiles in
            guard let from = tiles.firstIndex(where: { $0.id == id }), tiles.indices.contains(index) else { return }
            tiles = TileGrid.moved(tiles, from: from, to: index)
        }
    }

    func save(_ group: LightGroup) {
        if let index = groups.firstIndex(where: { $0.id == group.id }) { groups[index] = group } else { groups.append(group) }
        change { _ in }
    }

    func deleteGroup(_ id: UUID) {
        groups.removeAll { $0.id == id }
        change { _ in }
    }

    /// Disposition reçue de l'iPhone, sur la montre.
    func replace(groups: [LightGroup], tiles: [Tile]) {
        guard groups != self.groups || tiles != saved else { return }
        self.groups = groups
        change { $0 = tiles }
    }

    private func change(_ edit: (inout [Tile]) -> Void) {
        var next = tiles
        edit(&next)
        saved = next
        if let data = try? JSONEncoder().encode(Saved(groups: groups, tiles: saved)) { defaults.set(data, forKey: Self.key) }
    }
}

nonisolated extension HomeLayout.Tile {
    private enum Key: String, CodingKey { case id, colSpan, rowSpan, isWide }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        // `isWide` : première version de la grille, à deux colonnes.
        let wide = try values.decodeIfPresent(Bool.self, forKey: .isWide) ?? false
        self = try Self(
            id: values.decode(UUID.self, forKey: .id),
            colSpan: values.decodeIfPresent(Int.self, forKey: .colSpan) ?? (wide ? 4 : 2),
            rowSpan: values.decodeIfPresent(Int.self, forKey: .rowSpan) ?? 1
        ).clamped
    }

    var clamped: Self { Self(id: id, colSpan: min(max(colSpan, 1), TileGrid.columns), rowSpan: min(max(rowSpan, 1), TileGrid.rows)) }
    var size: String { "\(colSpan)×\(rowSpan)" }
}
