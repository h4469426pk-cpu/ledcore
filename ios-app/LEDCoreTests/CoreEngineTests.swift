import Foundation
import Testing
@testable import LEDCore

struct CoreEngineTests {
    let directory = temporaryDirectory()
    let embedded: Data
    let on: JSONValue = ["type": "power", "on": true]
    let onHex = "7e 04 04 f0 00 01 ff 00 ef"

    init() throws { embedded = try embeddedBundle() }

    func engine() throws -> CoreEngine {
        CoreEngine(store: try BundleStore(directory: directory, embedded: embedded), host: .inert)
    }
    /// Le vrai bundle, suivi d'une modification.
    func variant(_ script: String) -> Data { embedded + Data("\n\(script)\n".utf8) }
    func barOn(_ engine: CoreEngine) throws -> String? {
        try engine.encode(driver: "magic-light-bar", state: nil, command: on).writes.first?.bytes.hex
    }

    @Test func leBundleEmbarquéFonctionneSansMac() throws {
        let engine = try engine()
        #expect(engine.active == nil)
        #expect(engine.lastProblem == nil)
        #expect(engine.drivers.map(\.id) == ["zengge-lednetwf", "magic-light-bar"])
        #expect(try barOn(engine) == onHex)
    }

    @Test func unBundleValideEstInstalléPuisRechargéAuLancement() async throws {
        let data = variant("// v2")
        let first = try engine()
        try await first.install(data, manifest: manifest(data))
        #expect(first.active?.sha256 == BundleStore.sha256(data))
        let relaunched = try engine()
        #expect(relaunched.active?.sha256 == BundleStore.sha256(data))
        #expect(try barOn(relaunched) == onHex)
    }

    @Test(arguments: [
        ("syntaxe", "const = ;"),
        ("exception au chargement", "throw new Error('x')"),
        ("trames témoins fausses", "LEDCore = { ...LEDCore, selfTest: () => ({ ok: false, failures: ['barre ON'] }) }"),
        ("API inconnue", "LEDCore = { ...LEDCore, apiVersion: 99 }"),
        ("pilotes illisibles", "LEDCore = { ...LEDCore, drivers: [{ id: 1 }] }"),
        ("cœur absent", "LEDCore = undefined"),
    ])
    func unBundleCorrompuEstRefuséSansToucherÀLActif(_ name: String, _ script: String) async throws {
        let engine = try engine()
        let good = variant("// bon")
        try await engine.install(good, manifest: manifest(good))
        let bad = variant(script)
        await #expect(throws: CoreError.self) { try await engine.install(bad, manifest: manifest(bad, builtAt: 2)) }
        #expect(engine.active?.sha256 == BundleStore.sha256(good))
        #expect(try barOn(engine) == onHex)
        #expect(!engine.wants(manifest(bad)), "ne doit pas être retéléchargé en boucle")
        engine.forgetRejections()
        #expect(engine.wants(manifest(bad)))
        #expect(try self.engine().active?.sha256 == BundleStore.sha256(good))
    }

    @Test func unTransfertAbîméEstRefuséMaisPeutÊtreRetenté() async throws {
        let engine = try engine()
        let data = variant("// v2")
        var damaged = data
        damaged[100] ^= 1
        await #expect(throws: CoreError.self) { try await engine.install(damaged, manifest: manifest(data)) }
        #expect(engine.active == nil)
        #expect(engine.wants(manifest(data)))
    }

    @Test func unBundlePlusAncienEstRefusé() async throws {
        let engine = try engine()
        let (new, old) = (variant("// nouveau"), variant("// ancien"))
        try await engine.install(new, manifest: manifest(new, builtAt: 20))
        await #expect(throws: CoreError.self) { try await engine.install(old, manifest: manifest(old, builtAt: 10)) }
        #expect(engine.active?.sha256 == BundleStore.sha256(new))
    }

    @Test func uneBoucleInfinieNeBloquePasLApp() async throws {
        await #expect(throws: CoreError.invalidBundle("ne répond pas")) {
            try await CoreRuntime.validate("while (true) {}", timeout: 0.3)
        }
    }

    @Test func rollbackQuandUnBundleActifPlante() async throws {
        let engine = try engine()
        let good = variant("// bon")
        // Passe toutes les validations, mais échoue à la première vraie commande.
        let faulty = variant("LEDCore = { ...LEDCore, encode: () => undefined.boom }")
        try await engine.install(good, manifest: manifest(good))
        try await engine.install(faulty, manifest: manifest(faulty, builtAt: 2))
        #expect(engine.active?.sha256 == BundleStore.sha256(faulty))

        #expect(try barOn(engine) == onHex, "la commande doit aboutir avec la version précédente")
        #expect(engine.active?.sha256 == BundleStore.sha256(good))
        #expect(engine.lastProblem?.contains("Retour arrière") == true)
        #expect(!engine.wants(manifest(faulty)))
    }

    @Test func rollbackJusquAuBundleEmbarqué() async throws {
        let engine = try engine()
        let faulty = variant("LEDCore = { ...LEDCore, encode: () => ({ writes: 'illisible' }) }")
        try await engine.install(faulty, manifest: manifest(faulty))
        #expect(try barOn(engine) == onHex)
        #expect(engine.active == nil)
    }

    @Test func unFichierAbîméSurLIPhoneRamèneLaVersionPrécédente() async throws {
        let (v1, v2) = (variant("// v1"), variant("// v2"))
        let first = try engine()
        try await first.install(v1, manifest: manifest(v1))
        try await first.install(v2, manifest: manifest(v2, builtAt: 2))
        let file = directory.appending(path: "\(BundleStore.sha256(v2)).js")
        try Data("corrompu".utf8).write(to: file)

        let relaunched = try engine()
        #expect(relaunched.active?.sha256 == BundleStore.sha256(v1))
        #expect(try barOn(relaunched) == onHex)
    }

    @Test func unArrêtPendantLActivationRamèneLaVersionPrécédente() async throws {
        let (good, crashing) = (variant("// bon"), variant("// plante"))
        try await engine().install(good, manifest: manifest(good))
        let store = try BundleStore(directory: directory, embedded: embedded)
        try store.save(crashing, sha256: BundleStore.sha256(crashing))
        try store.update { $0.trial = BundleStore.sha256(crashing) }

        let relaunched = try engine()
        #expect(relaunched.active?.sha256 == BundleStore.sha256(good))
        #expect(relaunched.lastProblem != nil)
        #expect(!relaunched.wants(manifest(crashing)))
    }

    @Test func uneMiseÀJourDeLAppUtiliseSonPropreBundle() async throws {
        let cached = variant("// cache")
        try await engine().install(cached, manifest: manifest(cached))
        let store = try BundleStore(directory: directory, embedded: variant("// nouvelle app"))
        #expect(CoreEngine(store: store, host: .inert).active == nil)
    }

    @Test func unRefusVolontaireNeDéclenchePasDeRollback() async throws {
        let engine = try engine()
        let data = variant("// v2")
        try await engine.install(data, manifest: manifest(data))
        #expect(throws: CoreError.self) {
            try engine.encode(driver: "magic-light-bar", state: nil, command: ["type": "candle"])
        }
        #expect(engine.active != nil)
    }

    @Test func lesPontsFonctionnentEtLaSandboxResteMuette() async throws {
        final class Recorder { var writes: [String] = []; var logs: [String] = []; var storage: [String: String] = [:] }
        let recorder = Recorder()
        let host = CoreHost(
            write: { id, json in recorder.writes.append("\(id) \(json)") },
            log: { recorder.logs.append($0) },
            read: { recorder.storage[$0] },
            store: { recorder.storage[$0] = $1 }
        )
        let code = String(decoding: variant("""
            LEDCore = { ...LEDCore, demo() {
              host.storage.set('k', 'v');
              host.log(host.storage.get('k') + String(host.storage.get('absent')));
              host.ble.write('A', { bytes: [1] });
              host.timer.clear(host.timer.set(() => host.log('annulée'), 10));
              host.timer.set(() => host.log('minuterie'), 10);
              return true;
            } };
            """), as: UTF8.self)
        try await CoreRuntime.validate(code)
        #expect(recorder.logs.isEmpty)
        let runtime = try CoreRuntime(code: code, host: host)
        let result: Bool = try runtime.call("demo", [])
        #expect(result)
        #expect(recorder.writes == [#"A {"bytes":[1]}"#])
        #expect(await eventually { recorder.logs.count == 2 })
        #expect(recorder.logs == ["vnull", "minuterie"])
    }
}
