import Foundation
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

// `CoreRuntime` : JavaScriptCore sur iPhone, QuickJS sur la montre.
nonisolated extension CoreRuntime {
    static func validate(_ driver: DriverFile, core: String, timeout: TimeInterval = 3) async throws -> [DriverCheck] {
        try await sandboxed(timeout: timeout, onTimeout: .invalidDriver("le code ne répond pas")) {
            let runtime = try CoreRuntime(core: core, driver: driver, log: { _ in })
            let _: DriverInfo.Features = try runtime.call("describe", [])
            return try runtime.call("check", [])
        }
    }

    /// Exécute du JS pas encore digne de confiance dans un contexte jetable, hors du thread principal.
    /// shortcut: JavaScriptCore ne permet pas d'interrompre un script, une boucle infinie garde donc un thread occupé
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
