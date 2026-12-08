import Foundation
import Testing
@testable import LEDCore

struct DriverTests {
    let directory = temporaryDirectory()
    let on: JSONValue = ["type": "power", "on": true]
    let onHex = "7e 04 04 f0 00 01 ff 00 ef"
    let bar = "magic-light-bar", strip = "zengge-lednetwf"
    let builtins = try! JSONDecoder().decode([DriverFile].self, from: resource("drivers", "json")).map(\.id)

    func engine() throws -> CoreEngine { CoreEngine(store: try driverStore(directory)) }
    func sent(_ engine: CoreEngine, _ id: String) throws -> String? { try engine.encode(driver: id, state: nil, command: on).writes.first?.bytes.hex }
    func custom(_ code: String? = nil) -> DriverFile {
        var file = DriverFile(id: "custom-1", name: "Lampe", keywords: ["LAMP"], ble: .init(write: "FFE1"))
        if let code { file.code = code }
        return file
    }
    /// Répond `byte` à toute commande, sauf si `fault` y ajoute autre chose.
    func minimal(_ byte: Int, _ fault: String = "") -> String {
        "const driver = { commands: ['power'], encode(state, command) { \(fault); return { state, writes: [{ bytes: [\(byte)] }] }; } };"
    }

    // MARK: Base locale

    @Test func lePremierLancementInstalleLesPilotesIntégrés() throws {
        let engine = try engine()
        #expect(engine.problems.isEmpty)
        #expect(engine.drivers.map(\.id) == builtins)
        #expect(try sent(engine, bar) == onHex)
        #expect(try engine.encode(driver: strip, state: nil, command: ["type": "color", "r": 255, "g": 0, "b": 0]).writes.first?.bytes.hex
            == "00 00 80 00 00 08 09 0b 31 ff 00 00 00 00 0f 3f")
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty, "rien à copier tant que rien n'est modifié")
    }

    /// L'app croit `drivers.json` sur parole jusqu'au premier usage : chaque pilote doit s'exécuter ici et y être décrit fidèlement.
    @Test func lesPilotesIntégrésFontCeQueLeurFicheAnnonce() throws {
        let store = try driverStore(directory)
        for file in store.builtins {
            let runtime = try CoreRuntime(core: store.core, driver: file, log: { _ in })
            #expect(try runtime.call("describe", []) == store.features[file.id], "\(file.id)")
            let checks: [DriverCheck] = try runtime.call("check", [])
            #expect(!checks.isEmpty, "\(file.id)")
        }
    }

    @Test func unPiloteCrééSurvitAuRelancementPuisSeSupprime() async throws {
        let first = try engine()
        try await first.save(custom())
        #expect(try sent(first, "custom-1") == onHex, "le modèle de départ doit fonctionner tel quel")
        let relaunched = try engine()
        #expect(relaunched.library.last == custom())
        #expect(try sent(relaunched, "custom-1") == onHex)
        try relaunched.delete("custom-1")
        try relaunched.delete(bar)
        #expect(try engine().library.map(\.id) == builtins, "un pilote intégré ne se supprime pas")
    }

    @Test func unPiloteIntégréSeModifieEtSeRéinitialise() async throws {
        let first = try engine()
        try await first.save(custom())
        var edited = try #require(first.library.first { $0.id == bar })
        edited.code = minimal(1)
        try await first.save(edited)
        let relaunched = try engine()
        #expect(try sent(relaunched, bar) == "01")
        #expect(relaunched.isModified(edited))
        try relaunched.resetBuiltins()
        #expect(try sent(relaunched, bar) == onHex)
        #expect(try engine().library.count == builtins.count + 1, "les pilotes personnels restent")
    }

    @Test func uneMiseÀJourDeLAppNeRemplaceQueLesPilotesNonModifiés() async throws {
        let first = try engine()
        var edited = try #require(first.library.first { $0.id == bar })
        edited.author = "Moi"
        try await first.save(edited)
        var shipped = try JSONDecoder().decode([DriverFile].self, from: resource("drivers", "json"))
        // Les versions précédentes de l'app copiaient toutes les fiches.
        for file in shipped where file.id != bar { try file.json().write(to: directory.appending(path: "\(file.id).json")) }
        for index in shipped.indices { shipped[index].version = "9" }
        let store = try DriverStore(directory: directory, core: resource("core", "js"), builtins: JSONEncoder().encode(shipped))
        #expect(store.all().filter { $0.version != "9" }.map(\.id) == [bar])
    }

    // MARK: Sécurité

    @Test(arguments: [
        "const = ;", "throw new Error('x')", "const autre = 1;", "const driver = { commands: ['power'] };",
        "const driver = { commands: ['power'], encode: () => undefined.x };",
        "const driver = { commands: ['power'], encode: (state) => ({ state, writes: [{ bytes: [300] }] }) };",
        "const driver = { commands: ['power'], effects: 'arc-en-ciel', encode: (state) => ({ state, writes: [] }) };",
    ])
    func unCodeFautifEstRefuséSansToucherÀLaVersionActive(_ code: String) async throws {
        let engine = try engine()
        try await engine.save(custom(minimal(1)))
        await #expect(throws: (any Error).self) { try await engine.save(custom(code)) }
        #expect(try sent(engine, "custom-1") == "01")
        #expect(try sent(self.engine(), "custom-1") == "01")
    }

    @Test func uneErreurIndiqueSaLigne() async throws {
        let engine = try engine()
        await #expect { try await engine.test(custom("// un\n// deux\ninconnu();")) } throws: { $0.localizedDescription.contains("(ligne 3)") }
    }

    @Test func uneBoucleInfinieNeBloquePasLEssai() async throws {
        let core = String(decoding: try resource("core", "js"), as: UTF8.self)
        await #expect(throws: CoreError.invalidDriver("le code ne répond pas")) {
            try await CoreRuntime.validate(custom("while (true) {}"), core: core, timeout: 0.3)
        }
    }

    @Test func unPiloteQuiFauteEnServiceRevientÀSaVersionPrécédente() async throws {
        let engine = try engine()
        try await engine.save(custom(minimal(1)))
        // Réussit l'essai, échoue sur un état que seul un vrai appareil produit.
        try await engine.save(custom(minimal(2, "if (state.piège) undefined.x")))
        let result = try engine.encode(driver: "custom-1", state: ["piège": true], command: on)
        #expect(result.writes.first?.bytes == [1])
        #expect(engine.problems["custom-1"] != nil)
        #expect(engine.library.last?.code.contains("piège") == true, "le code fautif reste là pour être corrigé")
        #expect(try sent(engine, bar) == onHex, "les autres pilotes ne sont pas touchés")

        // Corriger ne doit pas faire passer la version fautive pour la dernière valide.
        try await engine.save(custom(minimal(3, "if (state.piège) undefined.y")))
        #expect(engine.problems.isEmpty)
        #expect(try engine.encode(driver: "custom-1", state: ["piège": true], command: on).writes.first?.bytes == [1])
    }

    @Test func unRefusVolontaireNeDéclenchePasDeRetourArrière() throws {
        let engine = try engine()
        #expect(throws: CoreError.self) { try engine.encode(driver: bar, state: nil, command: ["type": "candle"]) }
        #expect(engine.problems.isEmpty)
    }

    @Test func unPiloteQuiFigeLAppEstÉcartéAuLancementSuivant() async throws {
        let first = CoreEngine(store: try driverStore(directory), freezeLimit: 0.1)
        let slow = "if (state.lent) { const end = Date.now() + 300; while (Date.now() < end); }"
        try await first.save(custom(minimal(1, slow)))
        _ = try first.encode(driver: "custom-1", state: ["lent": true], command: on)
        let relaunched = try engine()
        #expect(relaunched.problems["custom-1"] != nil)
        #expect(relaunched.drivers.map(\.id) == builtins)
        try await relaunched.save(custom(minimal(2)))
        #expect(try sent(engine(), "custom-1") == "02")
    }

    // MARK: Partage

    @Test func lExportSeRéimporteÀLIdentique() throws {
        #expect(try DriverFile.read(custom().json()) == custom())
        let short = try DriverFile.read(Data(#"{"name":"Mini","ble":{"write":"0000ffe1-0000-1000-8000-00805f9b34fb"},"code":"x"}"#.utf8))
        #expect(short.ble.write == "FFE1")
        #expect(short.ble.writeMode == .auto)
    }

    @Test(arguments: [
        "du texte", "{}", #"{"name":"A","ble":{"write":"ZZZZ"},"code":""}"#, #"{"name":"A","ble":{"write":""},"code":""}"#,
        #"{"name":" ","ble":{"write":"FFE1"},"code":""}"#, #"{"id":"../../x","name":"A","ble":{"write":"FFE1"},"code":""}"#,
        #"{"id":"a:b","name":"A","ble":{"write":"FFE1"},"code":""}"#, #"{"format":99,"name":"A","ble":{"write":"FFE1"},"code":""}"#,
    ])
    func unFichierInvalideEstRefusé(_ text: String) {
        #expect(throws: DriverFile.Invalid.self) { try DriverFile.read(Data(text.utf8)) }
    }

    // MARK: Reconnaissance

    @Test func lesMotsClésRecommandentLeBonPilote() async throws {
        let engine = try engine()
        func matches(_ name: String?, services: [String] = [], data: [UInt8]? = nil) -> [String] {
            engine.matches(Discovery(id: UUID(), name: name, rssi: -50, serviceUUIDs: services, manufacturerData: data)).map { "\($0.driverId) \($0.confidence)" }
        }
        #expect(matches("LEDnetWF02003300") == ["\(strip) certain"])
        #expect(matches("lednet-x") == ["\(strip) certain"])
        #expect(matches("MELK-OC21   F2") == ["\(bar) certain"])
        #expect(matches("ELK-BLEDOM") == ["elk-bledom certain", "\(bar) certain"], "l'ancien pilote reste proposé")
        #expect(matches("ELK-BULB") == ["elk-bulb certain", "\(bar) certain"])
        #expect(matches("ihoment_H6001_1A2B").first == "govee-h6001 certain")
        #expect(matches("Govee_H6199_1A2B").first == "govee-rgbic certain")
        #expect(matches("Govee_H6999_1A2B") == ["govee-h6001 possible", "govee-bulb possible", "govee-rgbic-100 possible"], "modèle inconnu")
        #expect(matches("GVH5075_1A2B").isEmpty, "un thermomètre Govee n'est pas une lampe")
        #expect(matches("LED-012345") == ["jackyled certain"])
        #expect(matches("LEDBLE-012345") == ["led-lamp certain", "magic-blue certain"], "deux protocoles sous le même nom")
        #expect(matches("Triones-012345") == ["triones certain"])
        #expect(matches("Dream~012345") == ["dream certain"])
        #expect(matches("L7161") == ["l7161 certain"])
        #expect(matches("ihoment_H6159_1A2B").first == "govee-strip certain")
        #expect(matches(nil, services: ["FE0F"]) == ["philips-hue possible"])
        #expect(matches("NEEWER-RGB660") == ["neewer-rgb certain"])
        #expect(matches("NEEWER-SNL660") == ["neewer-cct certain"])
        #expect(matches("BELK-1").isEmpty)
        #expect(matches("Casque", services: ["180F"]).isEmpty)
        #expect(matches(nil, services: ["FFF0"]) == ["\(bar) possible"])
        #expect(matches(nil, data: [2, 0x5a]) == ["\(strip) certain"], "données constructeur, sans nom")
        #expect(matches("IOTBT123", data: [2, 0x5a]).isEmpty)

        var precise = custom()
        precise.keywords = ["MELK-OC21"]
        try await engine.save(precise)
        #expect(matches("MELK-OC21   F2") == ["custom-1 certain", "\(bar) certain"], "le mot-clé le plus précis d'abord")
    }

    #if os(iOS)
    @Test func laRecherchePorteSurNomMarqueEtMotsClés() throws {
        let library = try engine().library
        func found(_ search: String) -> [String] { library.filter { $0.answers(search) }.map(\.id) }
        #expect(found(" ") == builtins)
        #expect(found("zengge") == [strip])
        #expect(found("geek") == [bar])
        #expect(found("bledom") == ["elk-bledom"])
        #expect(found("xyz").isEmpty)
    }
    #endif

    // MARK: App

    #if os(iOS)
    @Test func lAppNeDemandePlusLeRéseauLocalEtDéclareSesIcônes() throws {
        let info = try #require(Bundle.main.infoDictionary)
        for key in ["NSLocalNetworkUsageDescription", "NSBonjourServices", "NSAppTransportSecurity"] { #expect(info[key] == nil) }
        let icons = (info["CFBundleIcons"] as? [String: Any])?["CFBundleAlternateIcons"] as? [String: Any] ?? [:]
        #expect(Set(icons.keys) == Set(AppIcon.allCases.compactMap(\.alternateName)))
        for icon in AppIcon.allCases { #expect(icon.image != nil, "\(icon.rawValue)") }
    }
    #endif

    @Test func laVagueEstContinue() {
        let now = Date.now
        #expect(Wave.color(now) == Wave.color(now + Wave.period))
        #expect(Wave.color(now) != Wave.color(now + Wave.period / 3))
    }
}
