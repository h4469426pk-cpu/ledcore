import Foundation
import JavaScriptCore
import Synchronization

nonisolated enum CoreError: LocalizedError, Equatable {
    /// Erreur levée par le JS. `name` distingue un refus volontaire (`Error`, `RangeError`) d'un bug.
    case script(name: String, message: String)
    case invalidDriver(String)
    case invalidResult(String)

    static let faults = ["TypeError", "ReferenceError", "SyntaxError"]

    var errorDescription: String? {
        switch self {
        case .script(_, let message): message
        case .invalidDriver(let reason): "Pilote inutilisable : \(reason)"
        case .invalidResult(let call): "Réponse illisible du pilote (\(call))"
        }
    }

    /// Vrai si l'erreur vient du pilote lui-même, pas de la commande demandée.
    var isDriverFault: Bool {
        switch self {
        case .script(let name, _): Self.faults.contains(name)
        case .invalidDriver, .invalidResult: true
        }
    }
}

/// Un contexte JavaScriptCore isolé : le noyau et au plus un pilote. À utiliser sur un seul thread.
nonisolated final class CoreRuntime {
    private let context: JSContext
    private let invoke: JSValue
    private static let driverURL = URL(filePath: "/pilote.js")

    init(core: String, driver: DriverFile?, log: @escaping (String) -> Void) throws {
        guard let context = JSContext(virtualMachine: JSVirtualMachine()) else {
            throw CoreError.invalidDriver("JavaScriptCore indisponible")
        }
        self.context = context
        // Seul pont vers l'app : ni Bluetooth, ni stockage, ni réseau.
        let host = JSValue(newObjectIn: context)!
        let write: @convention(block) (String) -> Void = { log(String($0.prefix(500))) }
        host.setObject(write, forKeyedSubscript: "log" as NSString)
        context.setObject(host, forKeyedSubscript: "host" as NSString)

        context.evaluateScript(core)
        try Self.throwPending(context)
        guard let invoke = context.evaluateScript("""
            (function (path, args) {
              const value = path.split('.').reduce((target, key) => target[key], LEDCore);
              const result = typeof value === 'function' ? value(...JSON.parse(args)) : value;
              return JSON.stringify(result ?? null);
            })
            """) else { throw CoreError.invalidDriver("chargement impossible") }
        self.invoke = invoke
        guard let driver else { return }

        let factory = context.evaluateScript(
            "(function (kit) {\n\(driver.code)\n;return typeof driver === 'undefined' ? undefined : driver;\n})", withSourceURL: Self.driverURL
        )
        try Self.throwPending(context)
        context.evaluateScript("(function (factory, formulas) { LEDCore.install(factory(LEDCore.kit), JSON.parse(formulas)); })")?
            .call(withArguments: [factory as Any, String(decoding: try JSONEncoder().encode(driver.formulas), as: UTF8.self)])
        try Self.throwPending(context)
    }

    func call<Result: Decodable>(_ path: String, _ arguments: [JSONValue]) throws -> Result {
        try Self.call(invoke, context, path, arguments)
    }

    private static func call<Result: Decodable>(
        _ invoke: JSValue, _ context: JSContext, _ path: String, _ arguments: [JSONValue]
    ) throws -> Result {
        let json = String(decoding: try JSONEncoder().encode(arguments), as: UTF8.self)
        let result = invoke.call(withArguments: [path, json])
        try throwPending(context)
        guard let text = result?.toString(),
              let value = try? JSONDecoder().decode(Result.self, from: Data(text.utf8))
        else { throw CoreError.invalidResult(path) }
        return value
    }

    private static func throwPending(_ context: JSContext) throws {
        guard let exception = context.exception else { return }
        context.exception = nil
        let name = exception.forProperty("name")?.toString() ?? "Error"
        var message = exception.forProperty("message")?.toString() ?? exception.toString() ?? ""
        // Utile à qui écrit le pilote ; un refus volontaire s'adresse, lui, à l'utilisateur.
        if CoreError.faults.contains(name), exception.forProperty("sourceURL")?.toString()?.hasSuffix(driverURL.lastPathComponent) == true,
           let line = exception.forProperty("line")?.toInt32(), line > 1 { message += " (ligne \(line - 1))" }
        throw CoreError.script(name: name, message: message)
    }

    // MARK: Sandbox

    static func validate(_ driver: DriverFile, core: String, timeout: TimeInterval = 3) async throws -> [DriverCheck] {
        try await sandboxed(timeout: timeout, onTimeout: .invalidDriver("le code ne répond pas")) {
            let runtime = try CoreRuntime(core: core, driver: driver, log: { _ in })
            let _: DriverInfo.Features = try runtime.call("describe", [])
            return try runtime.call("check", [])
        }
    }

    /// Exécute du JS pas encore digne de confiance dans un contexte jetable, hors du thread principal.
    /// shortcut: iOS ne permet pas d'interrompre un script, une boucle infinie garde donc un thread occupé
    /// jusqu'à la fermeture de l'app. Ces scripts ne sont essayés que sur demande, depuis l'éditeur ou le Laboratoire.
    static func sandboxed<Value: Sendable>(
        timeout: TimeInterval, onTimeout: CoreError, _ body: @escaping @Sendable () throws -> Value
    ) async throws -> Value {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Value, any Error>) in
            let pending = PendingResult(continuation)
            Thread.detachNewThread {
                pending.finish(Result { try body() })
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                pending.finish(.failure(onTimeout))
            }
        }
    }

    private final class PendingResult<Value: Sendable>: Sendable {
        private let continuation: Mutex<CheckedContinuation<Value, any Error>?>
        init(_ continuation: CheckedContinuation<Value, any Error>) { self.continuation = Mutex(continuation) }
        func finish(_ result: Result<Value, any Error>) {
            let waiting = continuation.withLock { value in
                defer { value = nil }
                return value
            }
            waiting?.resume(with: result)
        }
    }
}
