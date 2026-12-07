import Foundation

/// Base locale des pilotes : un fichier JSON par pilote, plus sa version précédente s'il a été modifié.
final class DriverStore {
    let core: String
    let builtins: [DriverFile]
    private let directory: URL

    init(directory: URL, core: Data, builtins: Data) throws {
        self.directory = directory
        self.core = String(decoding: core, as: UTF8.self)
        self.builtins = try JSONDecoder().decode([DriverFile].self, from: builtins)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Premier lancement, ou app mise à jour : un pilote intégré jamais modifié suit la version de l'app.
        for builtin in self.builtins where previous(builtin.id) == nil && current(builtin.id) != builtin { try write(builtin, to: file(builtin.id)) }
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
        if !currentIsFaulty, let current = current(driver.id), current != driver { try write(current, to: file(driver.id, ".previous")) }
        try write(driver, to: file(driver.id))
        if driver == builtin(driver.id) { remove(driver.id, ".previous") }
        remove(driver.id, ".blocked")
    }

    func delete(_ id: String) throws {
        try FileManager.default.removeItem(at: file(id))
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
    private func read(_ url: URL) -> DriverFile? { (try? Data(contentsOf: url)).flatMap { try? DriverFile.read($0) } }
    private func current(_ id: String) -> DriverFile? { read(file(id)) }
    private func previous(_ id: String) -> DriverFile? { read(file(id, ".previous")) }
    private func write(_ driver: DriverFile, to url: URL) throws { try driver.json().write(to: url, options: .atomic) }
    private func remove(_ id: String, _ suffix: String) { try? FileManager.default.removeItem(at: file(id, suffix)) }
}
