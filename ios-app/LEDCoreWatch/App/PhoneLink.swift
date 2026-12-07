import Foundation
import WatchConnectivity

/// Liaison avec l'iPhone. Les tests la remplacent.
protocol PhoneChannel: AnyObject {
    var onConfig: (Data) -> Void { get set }
    var onReachable: () -> Void { get set }
    var isReachable: Bool { get }
    /// Attend que la liaison soit prête à dire si l'iPhone est joignable.
    func start() async
    func request(_ data: Data) async throws -> Data
    /// Remplace l'envoi précédent s'il n'est pas encore parti. Arrive même si l'iPhone est absent pour l'instant.
    func report(_ states: Data)
}

final class SystemPhoneChannel: NSObject, PhoneChannel, WCSessionDelegate {
    var onConfig: (Data) -> Void = { _ in }
    var onReachable: () -> Void = {}
    private var session: WCSession { .default }

    var isReachable: Bool { session.activationState == .activated && session.isReachable }

    func start() async {
        if session.delegate == nil {
            session.delegate = self
            session.activate()
        }
        for _ in 0..<50 where session.activationState != .activated { try? await Task.sleep(for: .milliseconds(20)) }
    }

    func request(_ data: Data) async throws -> Data {
        // La session répond sur son propre fil : ces blocs ne doivent pas appartenir au fil principal.
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, any Error>) in
            session.sendMessageData(
                data, replyHandler: { @Sendable in continuation.resume(returning: $0) },
                errorHandler: { @Sendable in continuation.resume(throwing: $0) }
            )
        }
    }

    func report(_ states: Data) {
        guard session.activationState == .activated else { return }
        for transfer in session.outstandingUserInfoTransfers where transfer.userInfo["states"] != nil { transfer.cancel() }
        session.transferUserInfo(["states": states])
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) {
        deliver(session.receivedApplicationContext)
    }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        guard session.isReachable else { return }
        Task { @MainActor in onReachable() }
    }
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) { deliver(context) }
    /// Configuration trop grosse pour l'envoi habituel. Le fichier disparaît au retour de cette fonction.
    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard let data = try? Data(contentsOf: file.fileURL) else { return }
        Task { @MainActor in onConfig(data) }
    }

    private nonisolated func deliver(_ context: [String: Any]) {
        guard let data = context["config"] as? Data else { return }
        Task { @MainActor in onConfig(data) }
    }
}
