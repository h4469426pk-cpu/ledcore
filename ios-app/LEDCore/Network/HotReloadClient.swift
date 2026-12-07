import Foundation
import Observation

/// Garde le cœur JS à jour depuis le Mac : recherche, vérification, WebSocket, reconnexion.
@Observable
final class HotReloadClient {
    enum Status: Equatable {
        case stopped
        case notPaired
        case searching
        case connected(String)
        case failed(String)
    }

    struct Failure: LocalizedError {
        var message: String
        var errorDescription: String? { message }
    }

    private struct ServerMessage: Decodable {
        var core: CoreManifest?
        var lastError: String?
    }

    private(set) var status = Status.stopped
    /// Dernière erreur de compilation signalée par le Mac.
    private(set) var serverError: String?
    private(set) var pairing: Pairing?
    var manualAddress: String {
        didSet { defaults.set(manualAddress, forKey: "serverAddress") }
    }

    @ObservationIgnored private let engine: CoreEngine
    @ObservationIgnored private let log: LogStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let session: URLSession
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var server: URL?

    init(engine: CoreEngine, log: LogStore, pairing: Pairing?, defaults: UserDefaults = .standard) {
        self.engine = engine
        self.log = log
        self.pairing = pairing
        self.defaults = defaults
        manualAddress = defaults.string(forKey: "serverAddress") ?? ""
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        session = URLSession(configuration: configuration)
    }

    func pair(_ input: String) throws {
        guard let pairing = Pairing(input) else {
            throw Failure(message: "Code incomplet : 16 caractères attendus, affichés dans le terminal du Mac")
        }
        guard pairing.save() else { throw Failure(message: "Enregistrement dans le trousseau impossible") }
        self.pairing = pairing
        restart(force: true)
    }

    func unpair() {
        Pairing.delete()
        pairing = nil
        restart()
    }

    func start() {
        guard loop == nil else { return }
        guard let pairing else {
            status = .notPaired
            return
        }
        loop = Task { [weak self] in
            var attempt = 0
            while !Task.isCancelled {
                self?.status = .searching
                let began = ContinuousClock.now
                do {
                    try await self?.follow(pairing)
                } catch {
                    guard !Task.isCancelled, let self else { return }
                    status = .failed(error.localizedDescription)
                    server = nil
                }
                if ContinuousClock.now - began > .seconds(60) { attempt = 0 }
                try? await Task.sleep(for: BLEBridge.backoff(attempt + 1))
                attempt += 1
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        server = nil
        status = .stopped
    }

    /// `force` : redonne une chance aux bundles refusés.
    func restart(force: Bool = false) {
        if force { engine.forgetRejections() }
        stop()
        start()
    }

    // MARK: Session

    private func follow(_ pairing: Pairing) async throws {
        let (url, manifest) = try await locate(pairing)
        server = url
        status = .connected(url.host() ?? url.absoluteString)
        log.add(.info, "Mac connecté : \(url.absoluteString)")
        if let manifest { await sync(manifest, from: url, pairing) }

        var upgrade = request(url, "GET", "/api/ws", pairing: pairing)
        var parts = URLComponents(url: upgrade.url!, resolvingAgainstBaseURL: false)!
        parts.scheme = "ws"
        upgrade.url = parts.url
        let socket = session.webSocketTask(with: upgrade)
        socket.resume()
        // Un Mac en veille ne ferme pas la connexion : seul un ping le révèle.
        let heartbeat = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                socket.sendPing { error in if error != nil { socket.cancel() } }
            }
        }
        defer {
            heartbeat.cancel()
            socket.cancel(with: .goingAway, reason: nil)
        }
        try await withTaskCancellationHandler {
            while true {
                guard case .string(let text) = try await socket.receive() else { continue }
                let message = try JSONDecoder().decode(ServerMessage.self, from: Data(text.utf8))
                serverError = message.lastError
                if let error = message.lastError { log.add(.error, "Compilation sur le Mac : \(error)") }
                if let manifest = message.core { await sync(manifest, from: url, pairing) }
            }
        } onCancel: {
            socket.cancel()
        }
    }

    /// Premier serveur dont la signature correspond au code saisi. Les autres sont ignorés.
    private func locate(_ pairing: Pairing) async throws -> (URL, CoreManifest?) {
        let candidates: [URL]
        if manualAddress.isEmpty {
            candidates = await ServerDiscovery.find()
            if candidates.isEmpty { throw Failure(message: "Mac introuvable sur ce réseau") }
        } else {
            guard let url = ServerDiscovery.manualURL(manualAddress) else { throw Failure(message: "Adresse invalide") }
            candidates = [url]
        }
        var problem: any Error = Failure(message: "Mac introuvable")
        for url in candidates {
            do {
                let (data, _) = try await session.data(from: url.appending(path: "api/core/status"))
                let status = try JSONDecoder().decode(ServerMessage.self, from: data)
                guard let manifest = status.core else {
                    // Aucun bundle valide sur le Mac : rien à vérifier ici, le WebSocket l'exigera.
                    return (url, nil)
                }
                if pairing.isAuthentic(manifest) { return (url, manifest) }
                problem = Failure(message: "Code d'appairage différent de celui du Mac")
            } catch {
                problem = error
            }
        }
        throw problem
    }

    /// Une erreur ici ne coupe pas la liaison : le prochain enregistrement sur le Mac corrigera.
    private func sync(_ announced: CoreManifest, from url: URL, _ pairing: Pairing) async {
        guard pairing.isAuthentic(announced) else { return log.add(.error, "Bundle ignoré : signature invalide") }
        guard engine.wants(announced) else { return }
        do {
            let (data, response) = try await session.data(for: request(url, "GET", "/api/core/bundle", pairing: pairing))
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let header = http.value(forHTTPHeaderField: "x-ledcore-manifest"),
                  let manifest = try? JSONDecoder().decode(CoreManifest.self, from: Data(header.utf8)),
                  pairing.isAuthentic(manifest)
            else { throw Failure(message: "Réponse du Mac refusée") }
            guard engine.wants(manifest) else { return }
            try await engine.install(data, manifest: manifest)
            log.add(.info, "Cœur mis à jour : \(manifest.sha256.prefix(12))")
        } catch {
            log.add(.error, "Mise à jour du cœur : \(error.localizedDescription)")
        }
    }

    private func request(_ url: URL, _ method: String, _ path: String, body: Data = Data(), pairing: Pairing) -> URLRequest {
        var request = URLRequest(url: url.appending(path: path))
        let timestamp = Int(Date.now.timeIntervalSince1970 * 1000)
        request.httpMethod = method
        request.setValue(String(timestamp), forHTTPHeaderField: "x-ledcore-timestamp")
        request.setValue(
            pairing.sign(method: method, path: path, timestamp: timestamp, body: body),
            forHTTPHeaderField: "x-ledcore-signature"
        )
        if !body.isEmpty {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "content-type")
        }
        return request
    }

    /// Envoie un rapport au Mac (`/api/re/export` ou `/api/logs/upload`) et renvoie le nom du fichier créé.
    func upload(_ value: some Encodable, to path: String) async throws -> String {
        guard let server, let pairing else { throw Failure(message: "Mac non connecté") }
        let encoder = JSONEncoder()
        // Les millisecondes comptent pour relier une trame à une réaction.
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        }
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let body = try encoder.encode(value)
        let (data, response) = try await session.data(for: request(server, "POST", path, body: body, pairing: pairing))
        guard (response as? HTTPURLResponse)?.statusCode == 201 else {
            throw Failure(message: "Envoi refusé : \(String(decoding: data.prefix(200), as: UTF8.self))")
        }
        return try JSONDecoder().decode([String: String].self, from: data)["file"] ?? ""
    }
}
