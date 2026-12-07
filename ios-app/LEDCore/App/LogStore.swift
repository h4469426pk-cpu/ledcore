import Foundation
import Observation

@Observable
final class LogStore {
    enum Kind: String, Codable, CaseIterable { case tx = "TX", rx = "RX", error = "ERR", info = "INFO" }

    struct Entry: Codable, Identifiable {
        var id: Int
        var date: Date
        var kind: Kind
        var device: UUID?
        var characteristic: String?
        var text: String
    }

    private(set) var entries: [Entry] = []
    @ObservationIgnored private var nextID = 0

    func add(_ kind: Kind, device: UUID? = nil, characteristic: String? = nil, _ text: String) {
        entries.append(Entry(id: nextID, date: .now, kind: kind, device: device, characteristic: characteristic, text: text))
        nextID += 1
        if entries.count > 2500 { entries.removeFirst(500) }
    }

    func clear() { entries = [] }
}
