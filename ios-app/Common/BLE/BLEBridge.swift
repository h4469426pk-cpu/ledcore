import Foundation
import Observation

/// Plusieurs connexions simultanées, chacune avec sa file d'écriture et sa reconnexion automatique.
@Observable
final class BLEBridge {
    enum Link: Equatable {
        case disconnected
        case connecting
        case ready
        /// Connexion perdue, nouvel essai programmé.
        case retrying(attempt: Int)
        case failed(String)
    }

    struct Failure: LocalizedError {
        var message: String
        var errorDescription: String? { message }
    }

    /// Santé de la liaison depuis le lancement de l'app.
    struct Metrics: Codable, Equatable {
        var sent = 0
        var received = 0
        var errors = 0
        var reconnections = 0
        var rssi: Int?
        /// Moyenne glissante. Sans réponse, c'est seulement le temps pris par iOS pour accepter la trame.
        var latencyMs: Double?
    }

    private final class Session {
        /// nil : appareil ouvert par le Laboratoire, sans pilote.
        let gatt: DriverFile.BLE?
        var queue = WriteQueue()
        var withResponse = true
        var pumping = false
        var attempt = 0
        var readyAt: Date?
        var writeID = 0
        var write: CheckedContinuation<Void, any Error>?
        var retry: Task<Void, Never>?
        var setup: Task<Void, Never>?
        init(gatt: DriverFile.BLE?) { self.gatt = gatt }
    }

    private(set) var availability = BLEAvailability.unknown
    private(set) var isScanning = false
    private(set) var discoveries: [UUID: Discovery] = [:]
    private(set) var links: [UUID: Link] = [:]
    private(set) var services: [UUID: [GATTCharacteristic]] = [:]
    private(set) var subscriptions: [UUID: Set<String>] = [:]
    private(set) var metrics: [UUID: Metrics] = [:]

    @ObservationIgnored var onReady: ((UUID) -> Void)?
    @ObservationIgnored var onReceive: ((UUID, String, [UInt8]) -> Void)?

    @ObservationIgnored private let transport: any BLETransport
    @ObservationIgnored private let log: LogStore
    @ObservationIgnored private let pause: (Duration) async -> Void
    @ObservationIgnored private let timeout: Duration
    @ObservationIgnored private var sessions: [UUID: Session] = [:]

    /// `pause` sert au rythme des écritures et aux reconnexions ; `timeout` borne écritures et découverte GATT.
    init(
        transport: any BLETransport, log: LogStore, timeout: Duration = .seconds(5),
        pause: @escaping (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    ) {
        self.transport = transport
        self.log = log
        self.timeout = timeout
        self.pause = pause
        transport.onEvent = { [weak self] in self?.handle($0) }
    }

    func start() { transport.start() }

    func setScanning(_ scanning: Bool) {
        if scanning { discoveries = [:] }
        isScanning = scanning
        transport.setScanning(scanning)
    }

    // MARK: Connexions

    func connect(_ id: UUID, driver: DriverInfo) {
        if let session = sessions[id] {
            // Mêmes canaux et déjà en route : un pilote modifié ne doit pas couper la liaison.
            if session.gatt == driver.gatt, links[id] == .ready || links[id] == .connecting { return }
            drop(id)
        }
        sessions[id] = Session(gatt: driver.gatt)
        open(id)
    }

    /// Connexion sans pilote, pour le Laboratoire. Ne touche pas à une liaison existante.
    func explore(_ id: UUID) {
        guard sessions[id] == nil else { return }
        sessions[id] = Session(gatt: nil)
        open(id)
    }

    /// Une liaison existe, établie ou en cours.
    func isOpen(_ id: UUID) -> Bool { sessions[id] != nil }
    /// Tout ce qui était en file est parti.
    func isIdle(_ id: UUID) -> Bool { sessions[id].map { !$0.pumping && $0.queue.pending.isEmpty } ?? true }
    func isExploring(_ id: UUID) -> Bool { sessions[id].map { $0.gatt == nil } ?? false }

    func subscribe(_ id: UUID, characteristic: String, enabled: Bool) {
        guard links[id] == .ready else { return }
        transport.subscribe(id, characteristic: characteristic, enabled: enabled)
    }

    func read(_ id: UUID, characteristic: String) {
        guard links[id] == .ready else { return }
        transport.read(id, characteristic: characteristic)
    }

    func mtu(_ id: UUID) -> Int? { links[id] == .ready ? transport.mtu(id) : nil }

    func refreshRSSI() {
        for (id, link) in links where link == .ready { transport.readRSSI(id) }
    }

    func disconnect(_ id: UUID) {
        drop(id)
        links[id] = .disconnected
        transport.disconnect(id)
    }

    private func open(_ id: UUID) {
        links[id] = .connecting
        // Bluetooth pas encore prêt : l'événement `availability` relancera la connexion.
        if availability == .ready { transport.connect(id, service: sessions[id]?.gatt?.service) }
    }

    /// Oublie la session et débloque l'écriture qui attendait une réponse.
    private func drop(_ id: UUID) {
        guard let session = sessions.removeValue(forKey: id) else { return }
        subscriptions[id] = nil
        session.retry?.cancel()
        interrupt(session)
    }

    private func interrupt(_ session: Session) {
        session.setup?.cancel()
        session.queue.clear()
        session.write?.resume(throwing: Failure(message: "Connexion perdue"))
        session.write = nil
    }

    nonisolated static func backoff(_ attempt: Int) -> Duration {
        .seconds(min(30, 0.5 * pow(2, Double(attempt))))
    }

    private func lost(_ id: UUID, _ session: Session, _ error: String?) {
        interrupt(session)
        subscriptions[id] = nil
        metrics[id, default: Metrics()].reconnections += 1
        // Une liaison restée stable repart de zéro ; une liaison qui retombe aussitôt espace ses essais.
        if let readyAt = session.readyAt, Date.now.timeIntervalSince(readyAt) > 10 { session.attempt = 0 }
        session.readyAt = nil
        let attempt = session.attempt
        session.attempt += 1
        links[id] = .retrying(attempt: attempt + 1)
        log.add(.error, device: id, "Déconnecté\(error.map { " : \($0)" } ?? ""), essai \(attempt + 1)")
        session.retry?.cancel()
        session.retry = Task { [weak self, pause] in
            await pause(Self.backoff(attempt))
            guard let self, !Task.isCancelled, sessions[id] === session else { return }
            open(id)
        }
    }

    private func prepare(_ id: UUID, _ session: Session, _ found: [GATTCharacteristic]) {
        services[id] = found
        guard let gatt = session.gatt else { return ready(id, session) }
        let properties = { (uuid: String) in
            let same = found.filter { $0.uuid == uuid }
            return (same.first { $0.service == gatt.service } ?? same.first)?.properties ?? []
        }
        let write = properties(gatt.write)
        guard write.contains("write") || write.contains("writeWithoutResponse") else {
            log.add(.error, device: id, "Canal d'écriture \(gatt.write) introuvable")
            drop(id)
            links[id] = .failed("Canal \(gatt.write) introuvable : ce pilote ne correspond pas à l'appareil")
            transport.disconnect(id)
            return
        }
        // Le choix du pilote, sauf si la caractéristique ne le permet pas. Auto : avec réponse dès que c'est possible.
        session.withResponse = gatt.writeMode == .withoutResponse ? !write.contains("writeWithoutResponse") : write.contains("write")

        let notify = properties(gatt.notify)
        guard notify.contains("notify") || notify.contains("indicate") else { return ready(id, session) }
        session.setup = Task { [weak self, timeout] in
            try? await Task.sleep(for: timeout)
            guard let self, !Task.isCancelled, sessions[id] === session else { return }
            log.add(.error, device: id, "Pas de réponse à l'abonnement \(gatt.notify), on continue sans")
            ready(id, session)
        }
        transport.subscribe(id, characteristic: gatt.notify, enabled: true)
    }

    private func ready(_ id: UUID, _ session: Session) {
        guard links[id] == .connecting else { return }
        session.setup?.cancel()
        session.readyAt = .now
        links[id] = .ready
        log.add(.info, device: id, session.gatt == nil ? "Prêt, sans pilote" : "Prêt, écriture \(session.withResponse ? "avec" : "sans") réponse")
        onReady?(id)
    }

    // MARK: Écritures

    func enqueue(_ writes: [CoreWrite], to id: UUID) throws {
        guard let session = sessions[id], links[id] == .ready else { throw Failure(message: "Appareil non connecté") }
        writes.forEach { session.queue.append($0) }
        pump(id, session)
    }

    private func pump(_ id: UUID, _ session: Session) {
        guard !session.pumping else { return }
        session.pumping = true
        Task {
            defer { session.pumping = false }
            while sessions[id] === session, links[id] == .ready, let write = session.queue.next() {
                try? await send(write, to: id, session)
                await pause(.milliseconds(max(session.gatt?.intervalMs ?? 20, write.delayAfterMs)))
            }
        }
    }

    /// Envoie une trame et attend qu'elle soit partie. Le fuzzer en dépend : rien ne s'accumule dans la file,
    /// un arrêt est donc immédiat et la trame affichée est bien la dernière reçue par l'appareil.
    func write(_ write: CoreWrite, to id: UUID) async throws {
        guard let session = sessions[id] else { throw Failure(message: "Appareil non connecté") }
        while session.pumping {
            try await Task.sleep(for: .milliseconds(5))
        }
        guard sessions[id] === session, links[id] == .ready else { throw Failure(message: "Appareil non connecté") }
        session.pumping = true
        defer {
            session.pumping = false
            if !session.queue.pending.isEmpty { pump(id, session) }
        }
        try await send(write, to: id, session)
    }

    private func send(_ write: CoreWrite, to id: UUID, _ session: Session) async throws {
        let began = ContinuousClock.now
        do {
            try await transmit(write, to: id, session)
            let elapsed = (ContinuousClock.now - began) / .milliseconds(1)
            var updated = metrics[id] ?? Metrics()
            updated.sent += 1
            updated.latencyMs = updated.latencyMs.map { $0 * 0.8 + elapsed * 0.2 } ?? elapsed
            metrics[id] = updated
            log.add(.tx, device: id, characteristic: write.characteristic ?? session.gatt?.write, write.bytes.hex)
        } catch {
            metrics[id, default: Metrics()].errors += 1
            log.add(.error, device: id, "\(write.bytes.hex) : \(error.localizedDescription)")
            throw error
        }
    }

    private func transmit(_ write: CoreWrite, to id: UUID, _ session: Session) async throws {
        guard let characteristic = write.characteristic ?? session.gatt?.write else {
            throw Failure(message: "Choisissez un canal d'écriture")
        }
        session.writeID += 1
        let writeID = session.writeID
        let watchdog = Task { [weak self, timeout] in
            try? await Task.sleep(for: timeout)
            guard let self, !Task.isCancelled, session.writeID == writeID, let waiting = session.write else { return }
            session.write = nil
            waiting.resume(throwing: Failure(message: "Aucune réponse"))
            // Liaison muette : la couper relance une connexion propre.
            transport.disconnect(id)
        }
        defer { watchdog.cancel() }
        try await withCheckedThrowingContinuation { continuation in
            session.write = continuation
            transport.write(
                write.bytes, to: id, characteristic: characteristic, withResponse: write.withResponse ?? session.withResponse
            )
        }
    }

    // MARK: Événements

    private func handle(_ event: BLEEvent) {
        switch event {
        case .availability(let value):
            availability = value
            if value == .ready {
                if isScanning { transport.setScanning(true) }
                for (id, session) in sessions {
                    session.retry?.cancel()
                    open(id)
                }
            } else {
                // iOS n'annonce pas toujours les déconnexions quand le Bluetooth est coupé.
                for (id, session) in sessions {
                    session.retry?.cancel()
                    interrupt(session)
                    links[id] = .connecting
                }
            }
        case .discovered(var discovery):
            // Nom, services et données arrivent parfois dans des paquets séparés.
            if let known = discoveries[discovery.id] {
                discovery.name = discovery.name ?? known.name
                discovery.manufacturerData = discovery.manufacturerData ?? known.manufacturerData
                if discovery.serviceUUIDs.isEmpty { discovery.serviceUUIDs = known.serviceUUIDs }
            }
            discoveries[discovery.id] = discovery
        case .connected(let id, let found):
            guard let session = sessions[id] else { return transport.disconnect(id) }
            prepare(id, session, found)
        case .disconnected(let id, let error):
            guard let session = sessions[id], availability == .ready else { return }
            lost(id, session, error)
        case .subscribed(let id, let characteristic, let enabled, let error):
            guard let session = sessions[id] else { return }
            if enabled { subscriptions[id, default: []].insert(characteristic) } else { subscriptions[id]?.remove(characteristic) }
            if let error { log.add(.error, device: id, "Notifications indisponibles : \(error)") }
            ready(id, session)
        case .written(let id, let error):
            guard let session = sessions[id], let waiting = session.write else { return }
            session.write = nil
            if let error { waiting.resume(throwing: Failure(message: error)) } else { waiting.resume() }
        case .received(let id, let characteristic, let bytes):
            metrics[id, default: Metrics()].received += 1
            log.add(.rx, device: id, characteristic: characteristic, bytes.hex)
            onReceive?(id, characteristic, bytes)
        case .rssi(let id, let value):
            metrics[id, default: Metrics()].rssi = value
        }
    }
}
