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

    private final class Session {
        let driver: DriverInfo
        var queue = WriteQueue()
        var withResponse = true
        var pumping = false
        var attempt = 0
        var readyAt: Date?
        var writeID = 0
        var write: CheckedContinuation<Void, any Error>?
        var retry: Task<Void, Never>?
        var setup: Task<Void, Never>?
        init(driver: DriverInfo) { self.driver = driver }
    }

    private(set) var availability = BLEAvailability.unknown
    private(set) var isScanning = false
    private(set) var discoveries: [UUID: Discovery] = [:]
    private(set) var links: [UUID: Link] = [:]
    private(set) var services: [UUID: [GATTCharacteristic]] = [:]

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
            // Mêmes canaux et déjà en route : un cœur rechargé ne doit pas couper la liaison.
            if session.driver.gatt == driver.gatt, links[id] == .ready || links[id] == .connecting { return }
            drop(id)
        }
        sessions[id] = Session(driver: driver)
        open(id)
    }

    func disconnect(_ id: UUID) {
        drop(id)
        links[id] = .disconnected
        transport.disconnect(id)
    }

    private func open(_ id: UUID) {
        links[id] = .connecting
        // Bluetooth pas encore prêt : l'événement `availability` relancera la connexion.
        if availability == .ready { transport.connect(id) }
    }

    /// Oublie la session et débloque l'écriture qui attendait une réponse.
    private func drop(_ id: UUID) {
        guard let session = sessions.removeValue(forKey: id) else { return }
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
        let gatt = session.driver.gatt
        let properties = { (uuid: String) in found.first { $0.uuid.caseInsensitiveCompare(uuid) == .orderedSame }?.properties ?? [] }
        let write = properties(gatt.write)
        guard write.contains("write") || write.contains("writeWithoutResponse") else {
            log.add(.error, device: id, "Canal d'écriture \(gatt.write) introuvable")
            drop(id)
            links[id] = .failed("Canal \(gatt.write) introuvable : ce pilote ne correspond pas à l'appareil")
            transport.disconnect(id)
            return
        }
        // Le choix du pilote, sauf si la caractéristique ne le permet pas.
        session.withResponse = gatt.writeType == "withResponse" ? write.contains("write") : !write.contains("writeWithoutResponse")

        let notify = properties(gatt.notify)
        guard notify.contains("notify") || notify.contains("indicate") else { return ready(id, session) }
        session.setup = Task { [weak self, timeout] in
            try? await Task.sleep(for: timeout)
            guard let self, !Task.isCancelled, sessions[id] === session else { return }
            log.add(.error, device: id, "Pas de réponse à l'abonnement \(gatt.notify), on continue sans")
            ready(id, session)
        }
        transport.subscribe(id, characteristic: gatt.notify)
    }

    private func ready(_ id: UUID, _ session: Session) {
        guard links[id] == .connecting else { return }
        session.setup?.cancel()
        session.readyAt = .now
        links[id] = .ready
        log.add(.info, device: id, "Prêt, écriture \(session.withResponse ? "avec" : "sans") réponse")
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
                do {
                    try await send(write, to: id, session)
                    log.add(.tx, device: id, write.bytes.hex)
                } catch {
                    log.add(.error, device: id, "\(write.bytes.hex) : \(error.localizedDescription)")
                }
                await pause(.milliseconds(max(session.driver.gatt.minIntervalMs, write.delayAfterMs)))
            }
        }
    }

    private func send(_ write: CoreWrite, to id: UUID, _ session: Session) async throws {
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
            transport.write(write.bytes, to: id, characteristic: session.driver.gatt.write, withResponse: session.withResponse)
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
        case .subscribed(let id, let error):
            guard let session = sessions[id] else { return }
            if let error { log.add(.error, device: id, "Notifications indisponibles : \(error)") }
            ready(id, session)
        case .written(let id, let error):
            guard let session = sessions[id], let waiting = session.write else { return }
            session.write = nil
            if let error { waiting.resume(throwing: Failure(message: error)) } else { waiting.resume() }
        case .received(let id, let characteristic, let bytes):
            log.add(.rx, device: id, bytes.hex)
            onReceive?(id, characteristic, bytes)
        }
    }
}
