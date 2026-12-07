import Foundation

/// iOS et watchOS donnent chacun leur identifiant au même appareil. L'app ne connaît que celui de l'iPhone ;
/// cette couche le traduit pour le Bluetooth de la montre.
final class MappedTransport: BLETransport {
    var onEvent: ((BLEEvent) -> Void)?
    /// Identifiant de l'iPhone → identifiant de la montre.
    private(set) var pairs: [UUID: UUID]
    private let transport: any BLETransport
    private let defaults: UserDefaults
    private static let key = "watch.pairs"

    init(_ transport: any BLETransport, defaults: UserDefaults) {
        self.transport = transport
        self.defaults = defaults
        pairs = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([UUID: UUID].self, from: $0) } ?? [:]
        transport.onEvent = { [weak self] in self?.forward($0) }
    }

    /// `local` : identifiant vu par la montre. nil : dissocie.
    func pair(_ id: UUID, with local: UUID?) {
        // Un même appareil ne peut pas en représenter deux.
        pairs = pairs.filter { $0.value != local }
        pairs[id] = local
        if let data = try? JSONEncoder().encode(pairs) { defaults.set(data, forKey: Self.key) }
    }

    private func outer(_ local: UUID) -> UUID { pairs.first { $0.value == local }?.key ?? local }
    private func inner(_ id: UUID) -> UUID { pairs[id] ?? id }

    private func forward(_ event: BLEEvent) {
        let translated: BLEEvent
        switch event {
        case .availability: translated = event
        case .discovered(var discovery):
            discovery.id = outer(discovery.id)
            translated = .discovered(discovery)
        case .connected(let id, let found): translated = .connected(outer(id), found)
        case .disconnected(let id, let error): translated = .disconnected(outer(id), error: error)
        case .written(let id, let error): translated = .written(outer(id), error: error)
        case .subscribed(let id, let characteristic, let enabled, let error):
            translated = .subscribed(outer(id), characteristic: characteristic, enabled: enabled, error: error)
        case .received(let id, let characteristic, let bytes): translated = .received(outer(id), characteristic: characteristic, bytes)
        case .rssi(let id, let value): translated = .rssi(outer(id), value)
        }
        onEvent?(translated)
    }

    func start() { transport.start() }
    func setScanning(_ scanning: Bool) { transport.setScanning(scanning) }
    func connect(_ id: UUID, service: String?) { transport.connect(inner(id), service: service) }
    func disconnect(_ id: UUID) { transport.disconnect(inner(id)) }
    func subscribe(_ id: UUID, characteristic: String, enabled: Bool) { transport.subscribe(inner(id), characteristic: characteristic, enabled: enabled) }
    func read(_ id: UUID, characteristic: String) { transport.read(inner(id), characteristic: characteristic) }
    func readRSSI(_ id: UUID) { transport.readRSSI(inner(id)) }
    func mtu(_ id: UUID) -> Int? { transport.mtu(inner(id)) }
    func write(_ bytes: [UInt8], to id: UUID, characteristic: String, withResponse: Bool) {
        transport.write(bytes, to: inner(id), characteristic: characteristic, withResponse: withResponse)
    }
}
