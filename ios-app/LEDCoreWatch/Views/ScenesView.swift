import SwiftUI
import WatchKit

/// Scènes de l'iPhone, effets calculés et effets propres à chaque modèle.
struct ScenesView: View {
    let model: AppModel
    let light: WatchLight
    @State private var notice: String?

    private var scenes: [LightScene] {
        (model.lighting.scenes + LightScene.presets).filter { !LightingController.orders(for: $0, among: light.devices).isEmpty }
    }
    private var drivers: [DriverInfo] {
        let used = Set(light.devices.map(\.driverID))
        return model.engine.drivers.filter { used.contains($0.id) && $0.commands.contains("effect") }
    }

    var body: some View {
        List {
            Group {
                if let problem = notice ?? model.sender.problem(light) { Text(problem).font(.caption2).foregroundStyle(.orange) }
                Section("Scènes") { ForEach(scenes) { scene in row(scene.name, scene.symbol) { activate(scene) } } }
                Section("Effets synchronisés") {
                    ForEach(model.engine.effects) { effect in
                        row(effect.name, "wand.and.rays") {
                            activate(LightScene(id: UUID(), name: effect.name, symbol: "", cycle: [[["type": "power", "on": true]]], animation: .init(id: effect.id, speed: 50)))
                        }
                    }
                }
                ForEach(drivers) { driver in
                    Section(driver.name) {
                        if driver.commands.contains("candle") { row("Bougie", "flame.fill") { send(["type": "candle", "speed": 50], driver) } }
                        ForEach(driver.effects, id: \.id) { effect in
                            row(effect.name, "sparkles") { send(["type": "effect", "id": .number(Double(effect.id)), "speed": 50], driver) }
                        }
                    }
                }
            }
            .themedRows()
        }
        .themedTitle("Scènes")
    }

    private func row(_ name: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            WKInterfaceDevice.current().play(.click)
            notice = nil
            action()
        } label: { Label(name, systemImage: symbol) }
    }

    private func activate(_ scene: LightScene) { Task { notice = await model.sender.activate(scene, on: light.devices) } }

    private func send(_ command: JSONValue, _ driver: DriverInfo) {
        model.sender.send([["type": "power", "on": true], command], to: light.devices.filter { $0.driverID == driver.id })
    }
}
