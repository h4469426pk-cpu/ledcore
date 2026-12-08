import Foundation

/// Base locale des pilotes : un fichier JSON par pilote créé ou modifié, plus sa version précédente. Un pilote intégré intact se lit dans l'app.
final class DriverStore {
    let core: String
    let builtins: [DriverFile]
    /// Ce que les pilotes intégrés savent faire, relevé par `npm run build`.
    let features: [String: DriverInfo.Features]
    private let directory: URL
    /// Fiches déjà lues et vérifiées. Seul `DriverStore` écrit dans ce dossier.
    private var cache: [URL: DriverFile] = [:]

    init(directory: URL, core: Data, builtins: Data) throws {
        self.directory = directory
        self.core = String(decoding: core, as: UTF8.self)
        let shipped = try JSONDecoder().decode([Shipped].self, from: builtins)
        self.builtins = shipped.map(\.file)
        features = shipped.reduce(into: [:]) { $0[$1.file.id] = $1.features }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // App mise à jour : un pilote intégré jamais modifié suit sa version.
        for builtin in self.builtins where current(builtin.id).map({ $0 != builtin }) == true && previous(builtin.id) == nil { try reset(builtin) }
    }

    func builtin(_ id: String) -> DriverFile? { builtins.first { $0.id == id } }

    /// Intégrés d'abord, puis par nom.
    func all() -> [DriverFile] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        let custom = names.compactMap { $0.wholeMatch(of: /([a-z0-9-]+)\.json/).map { String($0.1) } }.filter { builtin($0) == nil }
        return builtins.map { current($0.id) ?? $0 }
            + custom.compactMap { current($0) ?? previous($0) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// De la version voulue à la plus sûre.
    func versions(_ id: String) -> [DriverFile] {
        (isBlocked(id) ? [builtin(id)] : [current(id), previous(id), builtin(id)]).compactMap(\.self)
    }

    /// `currentIsFaulty` : la version précédente reste alors la dernière qui marchait.
    func save(_ driver: DriverFile, currentIsFaulty: Bool) throws {
        if !currentIsFaulty, let current = current(driver.id) ?? builtin(driver.id), current != driver { try write(current, to: file(driver.id, ".previous")) }
        try write(driver, to: file(driver.id))
        if driver == builtin(driver.id) { remove(driver.id, ".previous") }
        remove(driver.id, ".blocked")
    }

    func delete(_ id: String) throws {
        try FileManager.default.removeItem(at: file(id))
        cache[file(id)] = nil
        remove(id, ".previous")
        remove(id, ".blocked")
    }

    func reset(_ driver: DriverFile) throws {
        try write(driver, to: file(driver.id))
        remove(driver.id, ".previous")
        remove(driver.id, ".blocked")
    }

    /// Sa présence au lancement : ce pilote avait figé l'app.
    func blockFlag(_ id: String) -> URL { file(id, ".blocked") }
    func isBlocked(_ id: String) -> Bool { FileManager.default.fileExists(atPath: blockFlag(id).path) }

    private func file(_ id: String, _ suffix: String = "") -> URL { directory.appending(path: "\(id)\(suffix).json") }
    private func read(_ url: URL) -> DriverFile? {
        if let known = cache[url] { return known }
        cache[url] = (try? Data(contentsOf: url)).flatMap { try? DriverFile.read($0) }
        return cache[url]
    }
    private func current(_ id: String) -> DriverFile? { read(file(id)) }
    private func previous(_ id: String) -> DriverFile? { read(file(id, ".previous")) }
    private func write(_ driver: DriverFile, to url: URL) throws {
        cache[url] = nil
        try driver.json().write(to: url, options: .atomic)
    }
    private func remove(_ id: String, _ suffix: String) {
        cache[file(id, suffix)] = nil
        try? FileManager.default.removeItem(at: file(id, suffix))
    }
}

/// Une entrée de `drivers.json` : la fiche, et ce que `npm run build` y ajoute.
private nonisolated struct Shipped: Decodable {
    var file: DriverFile
    var features: DriverInfo.Features?

    private enum CodingKeys: CodingKey { case features }
    init(from decoder: any Decoder) throws {
        file = try DriverFile(from: decoder)
        features = try decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(DriverInfo.Features.self, forKey: .features)
    }
}
