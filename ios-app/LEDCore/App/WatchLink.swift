import UIKit
import WatchConnectivity

/// Liaison avec la montre. Les tests la remplacent.
protocol WatchChannel: AnyObject {
    var onReady: () -> Void { get set }
    var onRequest: (Data) async -> Data { get set }
    var onStates: (Data) -> Void { get set }
    /// Montre jumelée, avec l'app installée.
    var isReady: Bool { get }
    func start()
    func publish(_ config: Data) throws
}

/// Envoie la configuration à la montre et exécute les ordres qu'elle donne, sur les connexions de l'iPhone.
final class WatchLink {
    private let channel: (any WatchChannel)?
    private let devices: DeviceController
    private let home: HomeLayout
    private let lighting: LightingController
    private let shortcuts: ShortcutRunner
    private let defaults: UserDefaults
    private var sent: WatchConfig?
    private static let acknowledgedKey = "watch.acknowledged"

    init(
        channel: (any WatchChannel)?, devices: DeviceController, home: HomeLayout, lighting: LightingController,
        shortcuts: ShortcutRunner, defaults: UserDefaults
    ) {
        self.channel = channel
        self.devices = devices
        self.home = home
        self.lighting = lighting
        self.shortcuts = shortcuts
        self.defaults = defaults
        channel?.onReady = { [weak self] in
            // Autre montre, ou app réinstallée : elle n'a peut-être rien reçu.
            self?.sent = nil
            self?.publish()
        }
        channel?.onRequest = { [weak self] data in await self?.answer(data) ?? Data() }
        channel?.onStates = { [weak self] in self?.receive($0) }
    }

    func start() { channel?.start() }

    private var config: WatchConfig {
        let running = lighting.running?.devices ?? [], engine = devices.engine
        return WatchConfig(
            devices: devices.devices.map { device in
                // Un effet logiciel change de couleur dix fois par seconde : la montre garde celle de départ.
                guard running.contains(device.id), let known = sent?.devices.first(where: { $0.id == device.id }) else { return device }
                var device = device
                device.state = known.state
                return device
            },
            groups: home.groups, tiles: home.tiles, scenes: lighting.scenes, favorites: lighting.favorites,
            drivers: engine.files.filter { !engine.isBuiltin($0.id) || engine.isModified($0) },
            theme: Dictionary(uniqueKeysWithValues: WatchConfig.themeKeys.compactMap { key in defaults.string(forKey: key).map { (key, $0) } }),
            acknowledged: defaults.double(forKey: Self.acknowledgedKey)
        )
    }

    /// Sans effet si rien n'a changé.
    func publish() {
        guard let channel, channel.isReady else { return }
        let config = config
        guard config != sent else { return }
        var dated = config
        dated.date = Date.now.timeIntervalSince1970
        guard let data = try? JSONEncoder().encode(dated), (try? channel.publish(data)) != nil else { return }
        sent = config
    }

    private func answer(_ data: Data) async -> Data {
        guard let request = try? JSONDecoder().decode(WatchRequest.self, from: data), !request.isExpired else { return Data() }
        var reply = WatchReply()
        var orders: [ShortcutRunner.Order] = []
        for order in request.orders {
            if let device = devices.device(order.device) { orders.append((device, order.commands)) } else { reply.failures[order.device] = "appareil dissocié" }
        }
        reply.failures.merge(await shortcuts.attempt(orders)) { first, _ in first }
        let obeyed = orders.map(\.device).filter { reply.failures[$0.id] == nil }
        if let scene = request.animation, !obeyed.isEmpty { reply.isAnimating = await shortcuts.play(scene, on: obeyed) }
        for device in obeyed { reply.states[device.id] = devices.device(device.id)?.state }
        return (try? JSONEncoder().encode(reply)) ?? Data()
    }

    private func receive(_ data: Data) {
        guard let report = try? JSONDecoder().decode(WatchStates.self, from: data),
              report.date > defaults.double(forKey: Self.acknowledgedKey) else { return }
        defaults.set(report.date, forKey: Self.acknowledgedKey)
        // Un ordre donné ici depuis, ou l'état annoncé par un ruban, est plus récent.
        devices.adopt(report.states.filter { devices.changes[$0.key, default: 0] < report.date })
        publish()
    }
}

final class SystemWatchChannel: NSObject, WatchChannel, WCSessionDelegate {
    var onReady: () -> Void = {}
    var onRequest: (Data) async -> Data = { _ in Data() }
    var onStates: (Data) -> Void = { _ in }
    private var session: WCSession { .default }

    var isReady: Bool { WCSession.isSupported() && session.activationState == .activated && session.isPaired && session.isWatchAppInstalled }

    func start() {
        guard WCSession.isSupported() else { return }
        session.delegate = self
        session.activate()
    }

    func publish(_ config: Data) throws {
        for transfer in session.outstandingFileTransfers { transfer.cancel() }
        do {
            try session.updateApplicationContext(["config": config])
        } catch let error as WCError where error.code == .payloadTooLarge {
            let file = URL.temporaryDirectory.appending(path: "montre-\(UUID().uuidString).json")
            try config.write(to: file)
            session.transferFile(file, metadata: nil)
        }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) {
        Task { @MainActor in onReady() }
    }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) { Task { @MainActor in onReady() } }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    /// Changement de montre.
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    nonisolated func session(_ session: WCSession, didFinish transfer: WCSessionFileTransfer, error: (any Error)?) {
        try? FileManager.default.removeItem(at: transfer.file.fileURL)
    }

    nonisolated func session(_ session: WCSession, didReceiveMessageData data: Data, replyHandler: @escaping (Data) -> Void) {
        nonisolated(unsafe) let reply = replyHandler
        Task { @MainActor in
            // App en arrière-plan : le temps d'atteindre les LED et de libérer la liaison.
            let task = UIApplication.shared.beginBackgroundTask()
            reply(await onRequest(data))
            UIApplication.shared.endBackgroundTask(task)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo info: [String: Any]) {
        guard let data = info["states"] as? Data else { return }
        Task { @MainActor in onStates(data) }
    }
}
