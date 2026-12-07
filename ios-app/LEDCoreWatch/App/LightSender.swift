import Foundation
import Observation

/// Appareil ou groupe, tel que la montre le montre.
struct WatchLight: Identifiable {
    /// Si le groupe de tous les appareils a été supprimé sur l'iPhone.
    static let allID = UUID(uuidString: "1EDC0DE0-0000-4000-8000-0000000000A1")!
    var id: UUID
    var name: String
    var icon: String
    var devices: [SavedDevice]
    var isGroup: Bool { devices.count != 1 || devices[0].id != id }
}

/// Envoie les réglages de l'écran sans les empiler : un seul envoi en cours par appareil, puis la dernière valeur voulue.
@Observable
final class LightSender {
    /// Raison du dernier échec, par appareil.
    private(set) var problems: [UUID: String] = [:]

    @ObservationIgnored private var waiting: [UUID: [JSONValue]] = [:]
    @ObservationIgnored private var busy: Set<UUID> = []
    @ObservationIgnored private let router: WatchRouter
    @ObservationIgnored private let devices: DeviceController

    init(router: WatchRouter, devices: DeviceController) {
        self.router = router
        self.devices = devices
    }

    func isIdle(_ ids: [UUID]) -> Bool { ids.allSatisfy { waiting[$0] == nil && !busy.contains($0) } }
    func problem(_ light: WatchLight) -> String? {
        light.devices.lazy.compactMap { device in self.problems[device.id].map { light.isGroup ? "\(device.name) : \($0)" : $0 } }.first
    }

    func send(_ commands: [JSONValue], to targets: [SavedDevice]) { send(targets.map { ($0, commands) }) }

    func send(_ orders: [WatchRouter.Order]) {
        for (device, commands) in orders {
            let known = devices.driver(device.driverID)?.commands ?? []
            let able = commands.filter { known.contains($0["type"]?.string ?? "") }
            if able.isEmpty { problems[device.id] = "commande inconnue de son pilote" } else { waiting[device.id] = able.reduce(waiting[device.id] ?? [], Self.replace) }
        }
        pump()
    }

    /// 0 éteint, toute autre valeur rallume.
    func setBrightness(_ level: Int, of light: WatchLight) {
        send(level == 0 ? [["type": "power", "on": false]] : [["type": "power", "on": true], ["type": "brightness", "value": .number(Double(level))]], to: light.devices)
    }

    func setPower(_ on: Bool, of light: WatchLight) { send([["type": "power", "on": .bool(on)]], to: light.devices) }

    /// Une commande remplace celle du même genre qui attendait encore.
    static func replace(_ list: [JSONValue], _ command: JSONValue) -> [JSONValue] {
        func kind(_ command: JSONValue) -> String {
            let type = command["type"]?.string ?? ""
            return ["white", "effect"].contains(type) ? "color" : type
        }
        return list.filter { kind($0) != kind(command) } + [command]
    }

    private func pump() {
        let next = devices.devices.compactMap { device -> WatchRouter.Order? in
            guard !busy.contains(device.id), let commands = waiting.removeValue(forKey: device.id) else { return nil }
            return (device, commands)
        }
        // Un appareil qui vient d'échouer part seul : il ne fait plus attendre les autres.
        let suspects = next.filter { problems[$0.device.id] != nil }, healthy = next.filter { problems[$0.device.id] == nil }
        for batch in [healthy] + suspects.map({ [$0] }) where !batch.isEmpty {
            busy.formUnion(batch.map(\.device.id))
            Task {
                let failures = await router.attempt(batch)
                for (device, _) in batch {
                    busy.remove(device.id)
                    problems[device.id] = failures[device.id]
                }
                pump()
            }
        }
    }

    /// Renvoie une explication si l'animation de la scène n'a pas pu démarrer.
    func activate(_ scene: LightScene, on targets: [SavedDevice]) async -> String? {
        let orders = LightingController.orders(for: scene, among: targets)
        send(orders)
        guard scene.animation != nil else { return nil }
        while !isIdle(orders.map(\.device.id)) { try? await Task.sleep(for: .milliseconds(50)) }
        let obeyed = orders.map(\.device).filter { problems[$0.id] == nil }
        if obeyed.isEmpty { return nil }
        return await router.play(scene, on: obeyed) ? nil : "Couleur fixe : pour l'animation, ouvrez LEDCore sur l'iPhone."
    }
}
