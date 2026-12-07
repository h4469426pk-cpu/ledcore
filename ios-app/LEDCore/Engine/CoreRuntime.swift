import Foundation
import JavaScriptCore
import Synchronization

nonisolated enum CoreError: LocalizedError, Equatable {
    /// Erreur levée par le JS. `name` distingue un refus volontaire (`Error`, `RangeError`) d'un bug.
    case script(name: String, message: String)
    case invalidBundle(String)
    case invalidResult(String)

    var errorDescription: String? {
        switch self {
        case .script(_, let message): message
        case .invalidBundle(let reason): "Bundle refusé : \(reason)"
        case .invalidResult(let call): "Réponse illisible du cœur (\(call))"
        }
    }

    /// Vrai si l'erreur vient du bundle lui-même, pas de la commande demandée.
    var isBundleFault: Bool {
        switch self {
        case .script(let name, _): ["TypeError", "ReferenceError", "SyntaxError"].contains(name)
        case .invalidBundle, .invalidResult: true
        }
    }
}

/// Ce que l'app prête au JS, sous le nom global `host`.
nonisolated struct CoreHost {
    var write: (_ deviceID: String, _ writeJSON: String) -> Void
    var log: (String) -> Void
    var read: (_ key: String) -> String?
    var store: (_ key: String, _ value: String?) -> Void

    /// Sandbox de validation : rien ne sort, ni vers le Bluetooth ni vers le stockage.
    static var inert: CoreHost {
        CoreHost(write: { _, _ in }, log: { _ in }, read: { _ in nil }, store: { _, _ in })
    }
}

/// Un contexte JavaScriptCore isolé contenant un bundle. À utiliser sur un seul thread.
nonisolated final class CoreRuntime {
    static let supportedAPI = 1

    let drivers: [DriverInfo]
    let effects: [SoftwareEffect]
    private let context: JSContext
    private let invoke: JSValue
    private var timers: [Int: DispatchWorkItem] = [:]
    private var nextTimer = 1

    /// Charge le bundle et vérifie version, trames témoins et pilotes. Lève une erreur au moindre écart.
    init(code: String, host: CoreHost) throws {
        guard let context = JSContext(virtualMachine: JSVirtualMachine()) else {
            throw CoreError.invalidBundle("JavaScriptCore indisponible")
        }
        self.context = context
        let bridge = JSValue(newObjectIn: context)!
        context.setObject(bridge, forKeyedSubscript: "host" as NSString)

        context.evaluateScript(code)
        try Self.throwPending(context)
        guard let invoke = context.evaluateScript("""
            (function (path, args) {
              const value = path.split('.').reduce((target, key) => target[key], LEDCore);
              const result = typeof value === 'function' ? value(...JSON.parse(args)) : value;
              return JSON.stringify(result ?? null);
            })
            """) else { throw CoreError.invalidBundle("chargement impossible") }
        self.invoke = invoke

        struct SelfTest: Decodable { var ok: Bool; var failures: [String] }
        let api: Int = try Self.call(invoke, context, "apiVersion", [])
        guard api == Self.supportedAPI else {
            throw CoreError.invalidBundle("API \(api), l'app attend \(Self.supportedAPI)")
        }
        let test: SelfTest = try Self.call(invoke, context, "selfTest", [])
        guard test.ok else { throw CoreError.invalidBundle(test.failures.joined(separator: " ; ")) }
        drivers = try Self.call(invoke, context, "drivers", [])
        guard !drivers.isEmpty else { throw CoreError.invalidBundle("aucun pilote") }

        // Absents des bundles antérieurs au Jalon 3.
        effects = (try? Self.call(invoke, context, "softwareEffects", [])) ?? []

        install(host, on: bridge)
    }

    deinit { timers.values.forEach { $0.cancel() } }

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
        throw CoreError.script(
            name: exception.forProperty("name")?.toString() ?? "Error",
            message: exception.forProperty("message")?.toString() ?? exception.toString()
        )
    }

    // MARK: Ponts

    /// host.ble.write(id, write) · host.timer.set(fn, ms) / clear(id) · host.log(texte) · host.storage.get / set
    private func install(_ host: CoreHost, on bridge: JSValue) {
        func group(_ name: String) -> JSValue {
            let object = JSValue(newObjectIn: context)!
            bridge.setObject(object, forKeyedSubscript: name as NSString)
            return object
        }
        func define(_ name: String, on target: JSValue, _ block: Any) {
            target.setObject(block, forKeyedSubscript: name as NSString)
        }

        let write: @convention(block) (String, JSValue) -> Void = { id, value in
            let json = value.context.objectForKeyedSubscript("JSON")?.invokeMethod("stringify", withArguments: [value])
            host.write(id, json?.toString() ?? "")
        }
        define("write", on: group("ble"), write)

        let log: @convention(block) (String) -> Void = { host.log($0) }
        define("log", on: bridge, log)

        let storage = group("storage")
        let get: @convention(block) (String) -> Any = { host.read($0) ?? NSNull() }
        let set: @convention(block) (String, JSValue) -> Void = { key, value in
            host.store(key, value.isNull || value.isUndefined ? nil : value.toString())
        }
        define("get", on: storage, get)
        define("set", on: storage, set)

        let timer = group("timer")
        let schedule: @convention(block) (JSValue, Double) -> Int = { [weak self] callback, ms in
            self?.schedule(callback, after: ms) ?? 0
        }
        let clear: @convention(block) (Int) -> Void = { [weak self] id in
            self?.timers.removeValue(forKey: id)?.cancel()
        }
        define("set", on: timer, schedule)
        define("clear", on: timer, clear)
    }

    /// Une seule exécution par appel : le JS se réarme lui-même. Seul le contexte actif (thread principal) s'en sert.
    private func schedule(_ callback: JSValue, after ms: Double) -> Int {
        let id = nextTimer
        nextTimer += 1
        let item = DispatchWorkItem { [weak self] in
            guard let self, timers.removeValue(forKey: id) != nil else { return }
            callback.call(withArguments: [])
            if let exception = context.exception {
                context.exception = nil
                context.objectForKeyedSubscript("host")?.invokeMethod("log", withArguments: ["Minuterie : \(exception)"])
            }
        }
        timers[id] = item
        let delay = ms.isFinite ? min(max(ms, 10), 86_400_000) : 10
        DispatchQueue.main.asyncAfter(deadline: .now() + delay / 1000, execute: item)
        return id
    }

    // MARK: Sandbox

    static func validate(_ code: String, timeout: TimeInterval = 3) async throws {
        try await sandboxed(timeout: timeout, onTimeout: .invalidBundle("ne répond pas")) {
            _ = try CoreRuntime(code: code, host: .inert)
        }
    }

    /// Exécute du JS pas encore digne de confiance dans un contexte jetable, hors du thread principal.
    /// shortcut: iOS ne permet pas d'interrompre un script, une boucle infinie garde donc un thread occupé
    /// jusqu'à la fermeture de l'app. Le serveur écarte déjà ces bundles ; le Labo n'exécute un script que sur demande.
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
