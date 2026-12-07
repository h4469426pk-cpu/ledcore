import Foundation

/// Géométrie de la grille de Pilotage : 4 colonnes, chaque tuile au premier emplacement libre où elle tient.
nonisolated struct TileGrid: Equatable {
    typealias Tile = HomeLayout.Tile
    static let columns = 4, rows = 2
    static let spacing: CGFloat = 12

    var width: CGFloat
    /// Pour les grandes tailles de texte.
    var minHeight: CGFloat = 0

    private var column: CGFloat { max(0, (width - Self.spacing * CGFloat(Self.columns - 1)) / CGFloat(Self.columns)) }
    /// Cases carrées sur iPhone, moins hautes que larges sur un grand écran.
    private var row: CGFloat { max(min(column, 120), minHeight) }

    /// Ligne et colonne du coin supérieur gauche de chaque tuile, dans l'ordre reçu.
    static func cells(_ tiles: [Tile]) -> [(row: Int, column: Int)] {
        var taken: Set<[Int]> = []
        return tiles.map { tile in
            var row = 0
            while true {
                for column in 0...(columns - tile.colSpan) {
                    let wanted = (row..<row + tile.rowSpan).flatMap { r in (column..<column + tile.colSpan).map { [r, $0] } }
                    if taken.isDisjoint(with: wanted) {
                        taken.formUnion(wanted)
                        return (row, column)
                    }
                }
                row += 1
            }
        }
    }

    func frames(_ tiles: [Tile]) -> [UUID: CGRect] {
        Dictionary(uniqueKeysWithValues: zip(tiles, Self.cells(tiles)).map { tile, cell in
            (tile.id, CGRect(
                x: CGFloat(cell.column) * (column + Self.spacing), y: CGFloat(cell.row) * (row + Self.spacing),
                width: CGFloat(tile.colSpan) * (column + Self.spacing) - Self.spacing,
                height: CGFloat(tile.rowSpan) * (row + Self.spacing) - Self.spacing
            ))
        })
    }

    /// Même disposition, rangée dans l'ordre visible : une tuile qui a comblé un trou se déplace alors comme les autres.
    static func inReadingOrder(_ tiles: [Tile]) -> [Tile] {
        func placed(_ tiles: [Tile]) -> [UUID: [Int]] { Dictionary(uniqueKeysWithValues: zip(tiles, cells(tiles)).map { ($0.id, [$1.row, $1.column]) }) }
        let places = placed(tiles)
        let sorted = tiles.sorted { places[$0.id]!.lexicographicallyPrecedes(places[$1.id]!) }
        return placed(sorted) == places ? sorted : tiles
    }

    static func moved(_ tiles: [Tile], from: Int, to: Int) -> [Tile] {
        var next = tiles
        next.insert(next.remove(at: from), at: to)
        return next
    }

    /// Position dans l'ordre qui amène la tuile au plus près du doigt. Ne dépend pas de l'aperçu affiché : la cible n'oscille pas.
    func destination(_ tiles: [Tile], from: Int, translation: CGSize) -> Int {
        let id = tiles[from].id, start = frames(tiles)[id]!
        var best = (index: from, distance: CGFloat.infinity)
        // À égalité, l'ordre le moins bousculé.
        for index in tiles.indices.sorted(by: { (abs($0 - from), $0) < (abs($1 - from), $1) }) {
            let frame = frames(Self.moved(tiles, from: from, to: index))[id]!
            // La ligne compte davantage : une petite tuile lâchée au milieu d'une large prend sa place.
            let distance = hypot(start.minX + translation.width - frame.minX, 3 * (start.minY + translation.height - frame.minY))
            if distance < best.distance - 0.5 { best = (index, distance) }
        }
        return best.index
    }
}
