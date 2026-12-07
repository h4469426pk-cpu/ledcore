import CryptoKit
import Foundation

/// Bundles téléchargés, gardés sur l'iPhone : l'actif, le précédent, et en dernier recours celui de l'app.
final class BundleStore {
    struct Index: Codable, Equatable {
        var active: CoreManifest?
        var previous: CoreManifest?
        /// Bundle en cours d'activation. Encore présent au lancement = l'app s'est arrêtée pendant l'essai.
        var trial: String?
        var rejected: [String] = []
        /// Change quand l'app est mise à jour : son bundle est alors plus récent que le cache.
        var embedded: String
        var newestBuiltAt = 0
    }

    let embeddedCode: String
    private let directory: URL
    private(set) var index: Index

    init(directory: URL, embedded: Data) throws {
        self.directory = directory
        embeddedCode = String(decoding: embedded, as: UTF8.self)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let embeddedHash = Self.sha256(embedded)
        let saved = (try? Data(contentsOf: directory.appending(path: "index.json")))
            .flatMap { try? JSONDecoder().decode(Index.self, from: $0) }
        index = if let saved, saved.embedded == embeddedHash { saved } else { Index(embedded: embeddedHash) }
    }

    nonisolated static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    func update(_ change: (inout Index) -> Void) throws {
        var next = index
        change(&next)
        try JSONEncoder().encode(next).write(to: directory.appending(path: "index.json"), options: .atomic)
        index = next
        let kept = Set([next.active?.sha256, next.previous?.sha256, next.trial].compactMap { $0.map { "\($0).js" } })
        for file in (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        where file.hasSuffix(".js") && !kept.contains(file) {
            try? FileManager.default.removeItem(at: directory.appending(path: file))
        }
    }

    func save(_ data: Data, sha256: String) throws {
        try data.write(to: file(sha256), options: .atomic)
    }

    /// Relit un bundle en revérifiant son empreinte : un fichier abîmé n'est jamais exécuté.
    func code(for manifest: CoreManifest) throws -> String {
        let data = try Data(contentsOf: file(manifest.sha256))
        guard Self.sha256(data) == manifest.sha256 else { throw CoreError.invalidBundle("fichier local corrompu") }
        return String(decoding: data, as: UTF8.self)
    }

    /// Écarte un bundle et fait remonter le précédent.
    func reject(_ sha256: String) throws {
        try update { index in
            if index.active?.sha256 == sha256 {
                index.active = index.previous
                index.previous = nil
            }
            if index.previous?.sha256 == sha256 { index.previous = nil }
            if index.trial == sha256 { index.trial = nil }
            index.rejected = Array((index.rejected.filter { $0 != sha256 } + [sha256]).suffix(20))
        }
    }

    func file(_ sha256: String) -> URL { directory.appending(path: "\(sha256).js") }
}
