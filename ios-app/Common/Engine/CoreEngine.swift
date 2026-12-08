import Foundation
import Observation

/// Fait tourner les pilotes de la base locale, chacun dans son contexte, et revient en arrière si l'un d'eux est fautif.
@Observable
final class CoreEngine {
    /// Tous les pilotes enregistrés, même ceux qui ne se chargent pas.
    private(set) var library: [DriverFile] = []
    /// Ceux qui fonctionnent.
    private(set) var drivers: [DriverInfo] = []
    private(set) var effects: [SoftwareEffect] = []
    private(set) var problems: [String: String] = [:]

    @ObservationIgnored private let store: DriverStore
    @ObservationIgnored private let log: (String) -> Void
    /// Secondes au-delà desquelles un pilote est considéré comme bloqué.
    @ObservationIgnored private let freezeLimit: TimeInterval
    /// Noyau sans pilote, pour les effets logiciels.
    @ObservationIgnored private var base: CoreRuntime?
    /// `runtime` nil : pilote intégré pas encore utilisé. Un contexte coûte 1,6 Mo, inutile pour les lampes qu'on n'a pas.
    @ObservationIgnored private var active: [String: (file: DriverFile, info: DriverInfo, runtime: CoreRuntime?)] = [:]
    /// Versions plus sûres, pas encore essayées.
    @ObservationIgnored private var fallbacks: [String: [DriverFile]] = [:]

    init(store: DriverStore, freezeLimit: TimeInterval = 2, log: @escaping (String) -> Void = { _ in }) {
        self.store = store
        self.freezeLimit = freezeLimit
        self.log = log
        do {
            let base = try CoreRuntime(core: store.core, driver: nil, log: log)
            effects = try base.call("softwareEffects", [])
            self.base = base
        } catch { problems[""] = "Noyau inutilisable : \(error.localizedDescription)" }
        for driver in store.all() {
            if store.isBlocked(driver.id) { problems[driver.id] = "Cette version avait bloqué l'app : elle est désactivée. Corrigez son code puis enregistrez." }
            load(driver.id, store.versions(driver.id))
        }
        refresh()
    }

    private func load(_ id: String, _ versions: [DriverFile]) {
        active[id] = nil
        fallbacks[id] = []
        for (index, file) in versions.enumerated() {
            do {
                if let features = store.features[id], file == store.builtin(id) {
                    active[id] = (file, DriverInfo(file, features), nil)
                } else {
                    active[id] = try guarded(file) {
                        let runtime = try CoreRuntime(core: store.core, driver: file, log: log)
                        return (file, DriverInfo(file, try runtime.call("describe", [])), runtime)
                    }
                }
                fallbacks[id] = Array(versions.dropFirst(index + 1))
                return
            } catch { problems[id] = error.localizedDescription }
        }
    }

    private func runtime(_ id: String, _ file: DriverFile) throws -> CoreRuntime {
        if let runtime = active[id]?.runtime { return runtime }
        let runtime = try CoreRuntime(core: store.core, driver: file, log: log)
        active[id]?.runtime = runtime
        return runtime
    }

    private func refresh() {
        library = store.all()
        drivers = library.compactMap { active[$0.id]?.info }
    }

    // MARK: Base de pilotes

    func isBuiltin(_ id: String) -> Bool { store.builtin(id) != nil }
    func isModified(_ driver: DriverFile) -> Bool { store.builtin(driver.id).map { $0 != driver } ?? false }

    /// Exécute tout ce que le pilote déclare dans un contexte jetable. Renvoie les trames produites.
    func test(_ driver: DriverFile) async throws -> [DriverCheck] {
        try await CoreRuntime.validate(try driver.validated(), core: store.core)
    }

    /// Seule entrée de la base : rien n'est enregistré sans avoir passé l'essai.
    func save(_ driver: DriverFile) async throws {
        let driver = try driver.validated()
        _ = try await test(driver)
        try store.save(driver, currentIsFaulty: problems[driver.id] != nil)
        activate(driver.id)
    }

    func delete(_ id: String) throws {
        guard !isBuiltin(id) else { return }
        try store.delete(id)
        active[id] = nil
        problems[id] = nil
        refresh()
    }

    /// Remet les pilotes intégrés d'origine. Les pilotes personnels ne sont pas touchés.
    func resetBuiltins(_ ids: Set<String>? = nil) throws {
        for builtin in store.builtins where ids?.contains(builtin.id) ?? true {
            try store.reset(builtin)
            activate(builtin.id)
        }
    }

    private func activate(_ id: String) {
        problems[id] = nil
        load(id, store.versions(id))
        refresh()
    }

    /// Versions utilisées, dans l'ordre de la base.
    var files: [DriverFile] { library.compactMap { active[$0.id]?.file } }
    /// Les mêmes, pour les rapports.
    var fingerprints: [String: String] { active.mapValues(\.file.fingerprint) }

    // MARK: Reconnaissance

    /// Pilotes qui correspondent à l'annonce, du plus probable au moins probable.
    func matches(_ discovery: Discovery) -> [DriverMatch] {
        let name = discovery.name ?? ""
        let ad: JSONValue = [
            "name": discovery.name.map(JSONValue.string) ?? .null,
            "serviceUUIDs": .array(discovery.serviceUUIDs.map(JSONValue.string)),
            "manufacturerData": discovery.manufacturerData.map { .array($0.map { .number(Double($0)) }) } ?? .null,
        ]
        let found = drivers.compactMap { info -> (match: DriverMatch, score: Int)? in
            guard let file = active[info.id]?.file else { return nil }
            struct Hint: Decodable { var confidence: String; var mac: String?; var productId: Int? }
            let hint: Hint? = info.matches ? try? guarded(file) { try runtime(info.id, file).call("match", [ad]) } : nil
            let keyword = file.keywords.filter { Self.mentions($0, in: name) }.max { $0.count < $1.count }
            let service = file.serviceUUIDs.contains { uuid in discovery.serviceUUIDs.contains { $0.caseInsensitiveCompare(uuid) == .orderedSame } }
            guard hint != nil || keyword != nil || service else { return nil }
            let certain = keyword != nil || hint?.confidence == "certain"
            return (
                DriverMatch(driverId: info.id, confidence: certain ? "certain" : "possible", mac: hint?.mac, productId: hint?.productId),
                (certain ? 1000 : 0) + (keyword?.count ?? 0)
            )
        }
        return found.enumerated().sorted { ($1.element.score, $0.offset) < ($0.element.score, $1.offset) }.map(\.element.match)
    }

    func match(_ discovery: Discovery) -> DriverMatch? { matches(discovery).first }

    /// Au début d'un mot : « ELK- » ne reconnaît pas « BELK-1 ».
    static func mentions(_ keyword: String, in name: String) -> Bool {
        var start = name.startIndex
        while let range = name.range(of: keyword, options: .caseInsensitive, range: start..<name.endIndex) {
            if range.lowerBound == name.startIndex { return true }
            let before = name[name.index(before: range.lowerBound)]
            if !before.isLetter && !before.isNumber { return true }
            start = name.index(after: range.lowerBound)
        }
        return false
    }

    // MARK: Appels

    func encode(driver: String, state: JSONValue?, command: JSONValue) throws -> Encoded {
        try call(driver, "encode", [state ?? .null, command])
    }

    func decode(driver: String, state: JSONValue?, bytes: [UInt8]) throws -> JSONValue? {
        try call(driver, "decode", [state ?? .null, .array(bytes.map { .number(Double($0)) })])
    }

    func render(_ effect: String, phase: Double, rgb: RGBColor, index: Int, count: Int) throws -> RGBColor {
        guard let base else { throw CoreError.invalidDriver(problems[""] ?? "noyau absent") }
        return try base.call("renderEffect", [.string(effect), [
            "phase": .number(phase), "rgb": rgb.json, "index": .number(Double(index)), "count": .number(Double(count)),
        ]])
    }

    /// Outils du Laboratoire. Contexte jetable : une faute dans un checksum saisi à la main ne doit pas bloquer l'app.
    func lab<Result: Decodable & Sendable>(_ tool: String, _ arguments: [JSONValue]) async throws -> Result {
        let core = store.core
        return try await CoreRuntime.sandboxed(timeout: 3, onTimeout: .script(name: "Timeout", message: "Le script ne répond pas")) {
            try CoreRuntime(core: core, driver: nil, log: { _ in }).call("lab.\(tool)", arguments)
        }
    }

    /// Une faute du pilote charge sa version précédente, puis l'appel est refait.
    private func call<Result: Decodable>(_ id: String, _ path: String, _ arguments: [JSONValue]) throws -> Result {
        guard let file = active[id]?.file else { throw CoreError.invalidDriver(problems[id] ?? "« \(id) » absent de la base") }
        do {
            return try guarded(file) { try runtime(id, file).call(path, arguments) }
        } catch let error as CoreError where error.isDriverFault {
            let older = fallbacks[id] ?? []
            problems[id] = (older.isEmpty ? "Erreur : " : "Version précédente rétablie après une erreur : ") + error.localizedDescription
            if older.isEmpty { throw error }
            load(id, older)
            refresh()
            return try call(id, path, arguments)
        }
    }

    /// JavaScriptCore ne sait pas interrompre un script : s'il fige l'app, une marque l'écarte du prochain lancement.
    private func guarded<Result>(_ file: DriverFile, _ body: () throws -> Result) rethrows -> Result {
        if store.builtin(file.id) == file { return try body() }
        let alarm = Self.alarm(store.blockFlag(file.id), after: freezeLimit)
        defer { alarm.cancel() }
        return try body()
    }

    private nonisolated static func alarm(_ flag: URL, after delay: TimeInterval) -> DispatchWorkItem {
        let item = DispatchWorkItem { try? Data().write(to: flag) }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay, execute: item)
        return item
    }
}
