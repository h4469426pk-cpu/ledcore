import Foundation

/// Un contexte QuickJS isolé, watchOS n'ayant pas JavaScriptCore : le noyau et au plus un pilote. À utiliser sur un seul thread.
nonisolated final class CoreRuntime {
    private final class Log {
        let write: (String) -> Void
        init(_ write: @escaping (String) -> Void) { self.write = write }
    }

    private let script: OpaquePointer
    private let log: Log
    private static let driverFile = "pilote.js"
    /// Sous le délai après lequel `CoreEngine` juge l'app figée : ici, un script qui boucle est coupé.
    private static let limit = 1.5

    init(core: String, driver: DriverFile?, log write: @escaping (String) -> Void) throws {
        log = Log(write)
        guard let script = led_script_new({ info, text in
            Unmanaged<Log>.fromOpaque(info!).takeUnretainedValue().write(String(String(cString: text).prefix(500)))
        }, Unmanaged.passUnretained(log).toOpaque()) else { throw CoreError.invalidDriver("mémoire insuffisante") }
        self.script = script
        _ = try run(core + "\n;0", file: "core.js")
        guard let driver else { return }
        let formulas = try Self.literal(String(decoding: try JSONEncoder().encode(driver.formulas), as: UTF8.self))
        // Le code commence à la ligne 2, comme sur iPhone.
        _ = try run(
            "LEDCore.install((function (kit) {\n\(driver.code)\n;return typeof driver === 'undefined' ? undefined : driver;\n})(LEDCore.kit), JSON.parse(\(formulas))); 0",
            file: Self.driverFile
        )
    }

    deinit { led_script_free(script) }

    func call<Result: Decodable>(_ path: String, _ arguments: [JSONValue]) throws -> Result {
        let json = String(decoding: try JSONEncoder().encode(arguments), as: UTF8.self)
        let text = try run("""
            (function (path, args) {
              const value = path.split('.').reduce((target, key) => target[key], LEDCore);
              const result = typeof value === 'function' ? value(...JSON.parse(args)) : value;
              return JSON.stringify(result ?? null);
            })(\(try Self.literal(path)), \(try Self.literal(json)))
            """, file: "appel.js")
        guard let value = try? JSONDecoder().decode(Result.self, from: Data(text.utf8)) else { throw CoreError.invalidResult(path) }
        return value
    }

    /// Une chaîne JSON est aussi une chaîne JavaScript valide.
    private static func literal(_ text: String) throws -> String { String(decoding: try JSONEncoder().encode(text), as: UTF8.self) }

    private func run(_ source: String, file: String) throws -> String {
        var failed = false
        guard let result = source.withCString({ led_script_eval(script, $0, source.utf8.count, file, Self.limit, &failed) }) else {
            throw CoreError.invalidDriver("mémoire insuffisante")
        }
        defer { free(result) }
        let text = String(cString: result)
        guard failed else { return text }
        let parts = text.split(separator: "\n", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        let name = parts[0]
        var message = parts[2]
        // Coupé par le délai, ou à court de mémoire.
        if name == "InternalError" { throw CoreError.invalidDriver(message == "interrupted" ? "le code ne répond pas" : message) }
        // Utile à qui écrit le pilote ; un refus volontaire s'adresse, lui, à l'utilisateur.
        if CoreError.faults.contains(name), let place = parts[1].firstMatch(of: /([\w-]+\.js):(\d+)/), place.1 == Self.driverFile,
           let line = Int(place.2), line > 1 { message += " (ligne \(line - 1))" }
        throw CoreError.script(name: name, message: message)
    }
}
