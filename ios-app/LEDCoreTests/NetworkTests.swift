import Foundation
import Testing
@testable import LEDCore

struct NetworkTests {
    /// Valeurs produites par local-core-server/src/server/pairing.ts.
    @Test func mêmesSignaturesQueLeServeur() throws {
        let pairing = try #require(Pairing("0123-4567-89ab-cdef"))
        var manifest = CoreManifest(
            sha256: String(repeating: "ab", count: 32), size: 1234, builtAt: 1_765_000_000_000, apiVersion: 1,
            signature: "3fa896fec2c58179d0d651f301eb6b23ede13fb83d178a85e38dc6f0cc647a0b"
        )
        #expect(pairing.isAuthentic(manifest))
        #expect(Pairing("FFFFFFFFFFFFFFFF")?.isAuthentic(manifest) == false)
        manifest.size += 1
        #expect(!pairing.isAuthentic(manifest))
        #expect(
            pairing.sign(method: "POST", path: "/api/re/export", timestamp: 1_765_000_000_000, body: Data(#"{"reactions":[]}"#.utf8))
                == "105da03639cc5584fcb4ac98b8f224b1e8260f2c2eb0f2b45ad3d86709caf77a"
        )
    }

    @Test func saisieDuCode() {
        #expect(Pairing("oi23 4567 89AB cdef") == Pairing("0123456789ABCDEF"))
        #expect(Pairing("0123") == nil)
        #expect(Pairing("0123456789ABCDEU") == nil)
    }

    @Test func adresseManuelle() {
        #expect(ServerDiscovery.manualURL("192.168.1.40")?.absoluteString == "http://192.168.1.40:47800")
        #expect(ServerDiscovery.manualURL(" mac.local:5000 ")?.absoluteString == "http://mac.local:5000")
        #expect(ServerDiscovery.manualURL("") == nil)
        #expect(ServerDiscovery.manualURL("a b") == nil)
    }

    @Test func clésInfoPlist() {
        let info = Bundle.main.infoDictionary ?? [:]
        #expect(info["NSBluetoothAlwaysUsageDescription"] is String)
        #expect(info["NSLocalNetworkUsageDescription"] is String)
        #expect(info["NSBonjourServices"] as? [String] == ["_ledcore._tcp"])
        #expect(info["UIBackgroundModes"] as? [String] == ["bluetooth-central"])
    }

    /// Contre un vrai serveur, lancé à part : voir TEST_RUNNER_LEDCORE_* dans CLAUDE.md.
    nonisolated static let environment = ProcessInfo.processInfo.environment

    @Test(.enabled(if: environment["LEDCORE_CODE"] != nil), .timeLimit(.minutes(1)))
    func synchronisationAvecUnVraiServeur() async throws {
        let log = LogStore()
        // Embarque une variante : le bundle du serveur est donc différent et doit être téléchargé.
        let store = try BundleStore(directory: temporaryDirectory(), embedded: embeddedBundle() + Data("\n// app".utf8))
        let engine = CoreEngine(store: store, host: .inert)
        let client = HotReloadClient(
            engine: engine, log: log, pairing: Pairing(Self.environment["LEDCORE_CODE"]!), defaults: temporaryDefaults()
        )
        client.manualAddress = Self.environment["LEDCORE_ADDRESS"] ?? "" // vide : recherche Bonjour
        client.start()
        defer { client.stop() }
        for _ in 0..<10 where engine.active == nil { _ = await eventually { engine.active != nil } }
        #expect(engine.active != nil, "\(client.status) \(log.entries.map(\.text))")
        let file = try await client.upload(["reactions": ["essai"]], to: "/api/re/export")
        #expect(file.hasPrefix("re/"))
        let journal = try await client.upload(["entries": log.entries], to: "/api/logs/upload")
        #expect(journal.hasPrefix("logs/"))

        if Self.environment["LEDCORE_EXPECT_RELOAD"] != nil {
            let first = engine.activeSHA256
            for _ in 0..<10 where engine.activeSHA256 == first { _ = await eventually { engine.activeSHA256 != first } }
            #expect(engine.activeSHA256 != first, "rechargement par WebSocket")
        }
    }
}
