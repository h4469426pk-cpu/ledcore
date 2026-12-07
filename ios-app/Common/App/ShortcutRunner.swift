import Foundation

/// Message affiché ou lu par Raccourcis et Siri.
nonisolated struct ShortcutFailure: LocalizedError, CustomLocalizedStringResourceConvertible {
    var message: String
    var errorDescription: String? { message }
    var localizedStringResource: LocalizedStringResource { "\(message)" }
}

/// Exécute les raccourcis, app fermée comprise : connexion directe aux appareils mémorisés, envoi, puis libération.
final class ShortcutRunner {
    typealias Order = (device: SavedDevice, commands: [JSONValue])

    /// App à l'écran : ses connexions lui appartiennent, un raccourci ne les ferme pas.
    var isForeground = false

    /// Raison de ne pas toucher à un appareil, occupé par le Laboratoire.
    var refusal: (UUID) -> String? = { _ in nil }
    /// `expected` est à jour, rien n'est encore envoyé.
    var onStart: () -> Void = {}
    /// Appareils servis, état enregistré.
    var onFinish: () async -> Void = {}
    /// État visé par les raccourcis en cours.
    private(set) var expected: [UUID: JSONValue] = [:]

    private let devices: DeviceController
    private let lighting: LightingController
    private let log: LogStore
    private let timeout: Duration
    /// Laisse partir une écriture sans réponse, qu'iOS jetterait en coupant la liaison.
    private let linger = Duration.milliseconds(200)
    /// Raccourcis en cours par appareil : le dernier sorti ferme la liaison.
    private var leases: [UUID: Int] = [:]
    /// Tour de chacun : deux touchers rapprochés arrivent dans l'ordre.
    private var turns: [UUID: [UUID]] = [:]
    private var opened: Set<UUID> = []
    private var bridge: BLEBridge { devices.bridge }

    init(devices: DeviceController, lighting: LightingController, log: LogStore, timeout: Duration) {
        self.devices = devices
        self.lighting = lighting
        self.log = log
        self.timeout = timeout
    }

    /// Appareils choisis dans le raccourci, ou tous.
    func targets(_ ids: [UUID]?) throws -> [SavedDevice] {
        let chosen = ids.map { ids in devices.devices.filter { ids.contains($0.id) } } ?? devices.devices
        if chosen.isEmpty { throw ShortcutFailure(message: "Aucun appareil : ajoutez-en un dans LEDCore.") }
        return chosen
    }

    /// Luminosité visée du premier appareil allumé, comme l'affiche la Live Activity.
    func brightness(_ targets: [SavedDevice]) -> Int {
        let states = targets.map { LightState(expected[$0.id] ?? $0.state) }
        return Int((states.first(where: \.isOn) ?? states.first)?.brightness.rounded() ?? 100)
    }

    /// Renvoie les problèmes des appareils en échec. Lève une erreur si aucun n'a obéi.
    func run(_ orders: [Order]) async throws -> [String] {
        let failures = await attempt(orders)
        try Task.checkCancellation()
        return try Self.report(failures, orders)
    }

    static func report(_ failures: [UUID: String], _ orders: [Order]) throws -> [String] {
        let problems = orders.compactMap { order in failures[order.device.id].map { "\(order.device.name) : \($0)" } }.sorted()
        if problems.count == orders.count { throw ShortcutFailure(message: problems.joined(separator: "\n")) }
        return problems
    }

    /// Lance l'animation d'une scène déjà appliquée. Elle est calculée ici : iOS la suspendrait avec l'app.
    func play(_ scene: LightScene, on targets: [SavedDevice]) async -> Bool {
        guard isForeground else { return false }
        lighting.activate(scene, on: Set(targets.map(\.id)))
        return true
    }

    /// Raison de l'échec, par appareil.
    func attempt(_ orders: [Order]) async -> [UUID: String] {
        let deadline = ContinuousClock.now + timeout - linger
        lighting.leaveEffect(orders.filter { $0.commands.contains(where: Self.replacesEffect) }.map(\.device.id))
        let turn = UUID()
        for (device, commands) in orders {
            turns[device.id, default: []].append(turn)
            expected[device.id] = commands.reduce(expected[device.id] ?? device.state) { state, command in
                (try? devices.engine.encode(driver: device.driverID, state: state, command: command).state) ?? state
            }
        }
        onStart()
        bridge.start()
        let failures = await withTaskGroup(of: (UUID, String?).self) { group in
            for order in orders { group.addTask { (order.device.id, await self.deliver(order, turn, by: deadline)) } }
            var failures: [UUID: String] = [:]
            for await (id, failure) in group { failures[id] = failure }
            return failures
        }
        // iOS peut suspendre l'app dès la fin du raccourci.
        devices.save()
        await onFinish()
        return failures
    }

    private static func replacesEffect(_ command: JSONValue) -> Bool {
        command["type"] != "brightness" && command != ["type": "power", "on": true]
    }

    private func deliver(_ order: Order, _ turn: UUID, by deadline: ContinuousClock.Instant) async -> String? {
        let id = order.device.id
        defer {
            turns[id]?.removeAll { $0 == turn }
            if turns[id]?.isEmpty != false { (turns[id], expected[id]) = (nil, nil) }
        }
        do {
            if let reason = refusal(id) { throw ShortcutFailure(message: reason) }
            acquire(order.device)
            defer { release(id) }
            try await wait(until: deadline) {
                try self.checkBluetooth()
                if case .failed(let reason) = self.bridge.links[id] { throw ShortcutFailure(message: reason) }
                return self.bridge.links[id] == .ready && self.turns[id]?.first == turn
            }
            // Un ruban annonce son état réel à la connexion : s'en servir évite de repartir d'un état périmé.
            if devices.driver(order.device.driverID)?.commands.contains("query") == true {
                try? await wait(until: min(deadline, .now + .milliseconds(600))) { LightState(self.devices.device(id)?.state).power != nil }
            }
            let before = incidents(id)
            for command in order.commands { try devices.send(command, to: id) }
            try await wait(until: deadline) { self.bridge.isIdle(id) }
            guard incidents(id) == before, bridge.links[id] == .ready else {
                throw ShortcutFailure(message: log.entries.last { $0.kind == .error && $0.device == id }?.text ?? "envoi interrompu")
            }
            if opened.contains(id) { try? await Task.sleep(for: linger) }
            return nil
        } catch {
            log.add(.error, device: id, "Raccourci : \(error.localizedDescription)")
            return error.localizedDescription
        }
    }

    private func incidents(_ id: UUID) -> Int { bridge.metrics[id].map { $0.errors + $0.reconnections } ?? 0 }

    private func checkBluetooth() throws {
        switch bridge.availability {
        case .poweredOff: throw ShortcutFailure(message: "Bluetooth éteint")
        case .unauthorized: throw ShortcutFailure(message: "Bluetooth non autorisé pour LEDCore")
        case .unsupported: throw ShortcutFailure(message: "Bluetooth indisponible")
        case .unknown, .ready: break
        }
    }

    private func wait(until deadline: ContinuousClock.Instant, _ condition: () throws -> Bool) async throws {
        while try !condition() {
            guard .now < deadline else { throw ShortcutFailure(message: "pas de réponse dans le délai") }
            try await Task.sleep(for: .milliseconds(15))
        }
    }

    // MARK: Connexions

    private func acquire(_ device: SavedDevice) {
        leases[device.id, default: 0] += 1
        if !bridge.isOpen(device.id) { opened.insert(device.id) }
        // Par identifiant mémorisé, sans recherche. Sans effet si la liaison est déjà là.
        devices.connect(device)
    }

    private func release(_ id: UUID) {
        leases[id, default: 1] -= 1
        guard leases[id] == 0 else { return }
        leases[id] = nil
        if opened.remove(id) != nil, !isForeground { bridge.disconnect(id) }
    }
}
