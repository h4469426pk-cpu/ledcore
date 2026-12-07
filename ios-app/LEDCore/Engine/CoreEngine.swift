import Foundation
import Observation

/// Fait tourner le cœur JS actif, l'active, le remplace et revient en arrière si nécessaire.
@Observable
final class CoreEngine {
    private(set) var drivers: [DriverInfo] = []
    private(set) var effects: [SoftwareEffect] = []
    /// nil = bundle de secours embarqué dans l'app.
    private(set) var active: CoreManifest?
    private(set) var lastProblem: String?

    @ObservationIgnored private let store: BundleStore
    @ObservationIgnored private let host: CoreHost
    @ObservationIgnored private var runtime: CoreRuntime?
    @ObservationIgnored private var code = ""

    init(store: BundleStore, host: CoreHost) {
        self.store = store
        self.host = host
        if let crashed = store.index.trial {
            lastProblem = "L'app s'est arrêtée en activant \(crashed.prefix(12)) : version précédente rétablie."
            try? store.reject(crashed)
        }
        loadBest()
    }

    /// Actif, puis précédent, puis bundle embarqué.
    private func loadBest() {
        while let manifest = store.index.active {
            do {
                try load(try store.code(for: manifest), manifest)
                return
            } catch {
                lastProblem = error.localizedDescription
                // Sans index enregistrable, inutile d'insister : on passe au bundle embarqué.
                guard (try? store.reject(manifest.sha256)) != nil else { break }
            }
        }
        do {
            try load(store.embeddedCode, nil)
        } catch {
            lastProblem = "Bundle de secours inutilisable : \(error.localizedDescription)"
        }
    }

    private func load(_ code: String, _ manifest: CoreManifest?) throws {
        let next = try CoreRuntime(code: code, host: host)
        runtime = next
        self.code = code
        drivers = next.drivers
        effects = next.effects
        active = manifest
    }

    var activeSHA256: String { active?.sha256 ?? store.index.embedded }

    func wants(_ manifest: CoreManifest) -> Bool {
        manifest.sha256 != activeSHA256 && !store.index.rejected.contains(manifest.sha256)
    }

    /// Redonne une chance aux bundles refusés (synchronisation forcée) et accepte un bundle plus ancien.
    func forgetRejections() {
        try? store.update {
            $0.rejected = []
            $0.newestBuiltAt = 0
        }
    }

    /// Installe un bundle dont la signature a déjà été vérifiée. En cas d'échec, le bundle actif n'est pas touché.
    func install(_ data: Data, manifest: CoreManifest) async throws {
        guard data.count == manifest.size, BundleStore.sha256(data) == manifest.sha256 else {
            // Transfert abîmé : le bundle lui-même n'est pas en cause, on ne le met pas sur liste noire.
            throw CoreError.invalidBundle("empreinte SHA-256 incorrecte")
        }
        guard manifest.builtAt >= store.index.newestBuiltAt else {
            throw CoreError.invalidBundle("plus ancien que le dernier installé")
        }
        do {
            let code = String(decoding: data, as: UTF8.self)
            try await CoreRuntime.validate(code)
            try store.save(data, sha256: manifest.sha256)
            try store.update { $0.trial = manifest.sha256 }
            try load(code, manifest)
            try store.update { index in
                if index.active?.sha256 != manifest.sha256 { index.previous = index.active }
                index.active = manifest
                index.trial = nil
                index.newestBuiltAt = manifest.builtAt
            }
            lastProblem = nil
        } catch {
            lastProblem = error.localizedDescription
            if error is CoreError { try? store.reject(manifest.sha256) }
            throw error
        }
    }

    // MARK: Appels

    func match(_ discovery: Discovery) -> DriverMatch? {
        let ad: JSONValue = [
            "name": discovery.name.map(JSONValue.string) ?? .null,
            "serviceUUIDs": .array(discovery.serviceUUIDs.map(JSONValue.string)),
            "manufacturerData": discovery.manufacturerData.map { .array($0.map { .number(Double($0)) }) } ?? .null,
        ]
        let result: DriverMatch?? = try? call("match", [ad])
        return result ?? nil
    }

    func encode(driver: String, state: JSONValue?, command: JSONValue) throws -> Encoded {
        try call("encode", [.string(driver), state ?? .null, command])
    }

    func decode(driver: String, state: JSONValue?, bytes: [UInt8]) throws -> JSONValue? {
        try call("decode", [.string(driver), state ?? .null, .array(bytes.map { .number(Double($0)) })])
    }

    func render(_ effect: String, phase: Double, rgb: RGBColor, index: Int, count: Int) throws -> RGBColor {
        try call("renderEffect", [.string(effect), [
            "phase": .number(phase), "rgb": rgb.json, "index": .number(Double(index)), "count": .number(Double(count)),
        ]])
    }

    /// Outils du Labo. Contexte jetable : une faute dans un checksum saisi à la main ne doit ni bloquer l'app,
    /// ni être prise pour un bug du bundle et déclencher un retour arrière.
    func lab<Result: Decodable & Sendable>(_ tool: String, _ arguments: [JSONValue]) async throws -> Result {
        let code = code
        return try await CoreRuntime.sandboxed(timeout: 3, onTimeout: .script(name: "Timeout", message: "Le script ne répond pas")) {
            try CoreRuntime(code: code, host: .inert).call("lab.\(tool)", arguments)
        }
    }

    /// Un bug du bundle téléchargé déclenche le retour arrière, puis l'appel est refait une fois.
    private func call<Result: Decodable>(_ path: String, _ arguments: [JSONValue]) throws -> Result {
        guard let runtime else { throw CoreError.invalidBundle(lastProblem ?? "aucun cœur chargé") }
        do {
            return try runtime.call(path, arguments)
        } catch let error as CoreError where error.isBundleFault && active != nil {
            let faulty = active!.sha256
            try? store.reject(faulty)
            if store.index.active?.sha256 == faulty { throw error }
            loadBest()
            lastProblem = "Retour arrière après une erreur de \(faulty.prefix(12)) : \(error.localizedDescription)"
            return try call(path, arguments)
        }
    }
}
