import Foundation
import Observation

/// Fait exécuter chaque ordre par l'iPhone s'il est joignable, sinon par le Bluetooth de la montre.
/// Mêmes fonctions que `ShortcutRunner`, pour que les actions Siri soient communes aux deux apps.
@Observable
final class WatchRouter {
    typealias Order = ShortcutRunner.Order
    enum Route { case phone, direct }

    /// Chemin du dernier ordre réussi.
    private(set) var route: Route?
    /// État visé par les ordres en cours : l'écran réagit avant les LED.
    private(set) var expected: [UUID: JSONValue] = [:]
    var isForeground: Bool {
        get { local.isForeground }
        set { local.isForeground = newValue }
    }

    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored private var inFlight: [UUID: Int] = [:]
    @ObservationIgnored private var directQueue: Task<Void, Never>?
    @ObservationIgnored private var reporting: Task<Void, Never>?
    /// Appareils pilotés sans l'iPhone, et date du compte rendu qu'il n'a pas encore confirmé.
    @ObservationIgnored private var pending: [UUID: Double]
    @ObservationIgnored private let phone: any PhoneChannel
    @ObservationIgnored private let transport: MappedTransport
    @ObservationIgnored private let devices: DeviceController
    @ObservationIgnored private let local: ShortcutRunner
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let patience: Duration
    private static let key = "watch.pending"
    /// La montre ne tient pas plus de liaisons Bluetooth à la fois.
    static let maxLinks = 2

    init(
        phone: any PhoneChannel, transport: MappedTransport, devices: DeviceController, local: ShortcutRunner, defaults: UserDefaults,
        patience: Duration = .seconds(WatchRequest.lifetime)
    ) {
        self.phone = phone
        self.transport = transport
        self.devices = devices
        self.local = local
        self.defaults = defaults
        self.patience = patience
        pending = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([UUID: Double].self, from: $0) } ?? [:]
        // L'iPhone est prioritaire, et la barre n'accepte qu'une liaison.
        phone.onReachable = { [weak self] in self?.releaseLinks() }
    }

    func isPaired(_ id: UUID) -> Bool { transport.pairs[id] != nil }
    func state(_ device: SavedDevice) -> LightState { LightState(expected[device.id] ?? device.state) }

    // MARK: Comme ShortcutRunner

    func targets(_ ids: [UUID]?) throws -> [SavedDevice] { try local.targets(ids) }

    func brightness(_ targets: [SavedDevice]) -> Int {
        let states = targets.map(state)
        return Int((states.first(where: \.isOn) ?? states.first)?.brightness.rounded() ?? 100)
    }

    func run(_ orders: [Order]) async throws -> [String] {
        let failures = await attempt(orders)
        try Task.checkCancellation()
        return try ShortcutRunner.report(failures, orders)
    }

    func play(_ scene: LightScene, on targets: [SavedDevice]) async -> Bool {
        await phone.start()
        if phone.isReachable {
            let orders = targets.map { WatchRequest.Order(device: $0.id, commands: []) }
            return await ask(WatchRequest(orders: orders, animation: scene))?.isAnimating ?? false
        }
        let ready = targets.filter { devices.bridge.links[$0.id] == .ready }
        return ready.isEmpty ? false : await local.play(scene, on: ready)
    }

    // MARK: Chemins

    /// Raison de l'échec, par appareil.
    func attempt(_ orders: [Order]) async -> [UUID: String] {
        for (device, commands) in orders {
            inFlight[device.id, default: 0] += 1
            expected[device.id] = commands.reduce(expected[device.id] ?? device.state) { state, command in
                (try? devices.engine.encode(driver: device.driverID, state: state, command: command).state) ?? state
            }
        }
        defer {
            for (device, _) in orders {
                inFlight[device.id, default: 1] -= 1
                if inFlight[device.id] == 0 { (inFlight[device.id], expected[device.id]) = (nil, nil) }
            }
            onChange()
        }
        onChange()

        await phone.start()
        var failures: [UUID: String] = [:], rest = orders
        if phone.isReachable {
            for (device, _) in orders where devices.bridge.isOpen(device.id) { devices.bridge.disconnect(device.id) }
            if let reply = await ask(WatchRequest(orders: orders.map { .init(device: $0.device.id, commands: $0.commands) })) {
                devices.adopt(reply.states)
                for id in reply.states.keys { pending[id] = nil }
                failures = reply.failures
                rest = orders.filter { failures[$0.device.id] != nil }
                if rest.count < orders.count { route = .phone }
            }
        }
        // L'iPhone peut être joignable mais loin des LED.
        for (device, _) in rest where !isPaired(device.id) {
            failures[device.id] = failures[device.id] ?? "iPhone injoignable, et appareil pas encore associé à la montre"
        }
        let direct = rest.filter { isPaired($0.device.id) }
        guard !direct.isEmpty else { return failures }
        // Un envoi à la fois : deux envois se disputeraient les liaisons.
        // shortcut: un appareil absent retarde donc les autres de 5 s, à revoir si la montre tient plus de liaisons.
        let previous = directQueue
        let (finished, finish) = AsyncStream<Void>.makeStream()
        directQueue = Task { for await _ in finished {} }
        defer { finish.finish() }
        await previous?.value
        for start in stride(from: 0, to: direct.count, by: Self.maxLinks) {
            let batch = Array(direct[start..<min(start + Self.maxLinks, direct.count)])
            makeRoom(for: batch.map(\.device.id))
            let problems = await local.attempt(batch)
            for (device, _) in batch {
                failures[device.id] = problems[device.id]
                guard problems[device.id] == nil else { continue }
                route = .direct
                pending[device.id] = Date.now.timeIntervalSince1970
            }
        }
        scheduleReport()
        return failures
    }

    /// nil : pas de réponse exploitable. L'iPhone ignore un ordre trop vieux, la montre peut donc agir à sa place.
    private func ask(_ request: WatchRequest) async -> WatchReply? {
        guard let data = try? JSONEncoder().encode(request) else { return nil }
        let answer = await withCheckedContinuation { (continuation: CheckedContinuation<Data?, Never>) in
            var waiting: CheckedContinuation<Data?, Never>? = continuation
            let finish = { (data: Data?) in
                waiting?.resume(returning: data)
                waiting = nil
            }
            let timer = Task {
                try? await Task.sleep(for: patience)
                finish(nil)
            }
            Task {
                finish(try? await phone.request(data))
                timer.cancel()
            }
        }
        return answer.flatMap { try? JSONDecoder().decode(WatchReply.self, from: $0) }
    }

    private func makeRoom(for ids: [UUID]) {
        var others = devices.devices.map(\.id).filter { !ids.contains($0) && devices.bridge.isOpen($0) }
        while others.count + ids.count > Self.maxLinks, let id = others.popLast() { devices.bridge.disconnect(id) }
    }

    func releaseLinks() {
        for device in devices.devices where devices.bridge.isOpen(device.id) && inFlight[device.id] == nil { devices.bridge.disconnect(device.id) }
    }

    // MARK: Comptes rendus

    /// À l'écran, un seul compte rendu pour toute une série de réglages.
    private func scheduleReport() {
        guard isForeground else { return report() }
        reporting?.cancel()
        reporting = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { report() }
        }
    }

    func report() {
        reporting?.cancel()
        reporting = nil
        guard !pending.isEmpty else { return }
        let date = Date.now.timeIntervalSince1970
        var states: [UUID: JSONValue] = [:]
        for id in pending.keys {
            pending[id] = date
            states[id] = devices.device(id)?.state
        }
        savePending()
        if let data = try? JSONEncoder().encode(WatchStates(date: date, states: states)) { phone.report(data) }
    }

    /// Appareils dont l'état connu ici est plus récent que celui de l'iPhone.
    func unconfirmed(since acknowledged: Double) -> Set<UUID> {
        pending = pending.filter { $0.value > acknowledged }
        savePending()
        return Set(pending.keys)
    }

    private func savePending() { if let data = try? JSONEncoder().encode(pending) { defaults.set(data, forKey: Self.key) } }
}
