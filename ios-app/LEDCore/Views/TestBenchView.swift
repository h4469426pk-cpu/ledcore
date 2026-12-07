import SwiftUI

/// Envoie chaque commande une par une et note ce que fait vraiment l'appareil.
struct TestBenchView: View {
    struct Step: Identifiable {
        var id: String
        var expected: String
        var command: JSONValue
    }

    struct Report: Encodable {
        struct Reaction: Encodable {
            var step: String
            var expected: String
            var frames: [String]
            var worked: Bool
        }
        var kind = "test-bench"
        var device: SavedDevice?
        var advertisement: Discovery?
        var services: [GATTCharacteristic]
        var coreSHA256: String
        var note: String
        var reactions: [Reaction]
        var log: [LogStore.Entry]
    }

    let model: AppModel
    let id: UUID
    @State private var sent: [String: [String]] = [:]
    @State private var results: [String: Bool] = [:]
    @State private var note = ""
    @State private var message: String?

    private static let steps: [Step] = [
        Step(id: "ON", expected: "S'allume", command: ["type": "power", "on": true]),
        Step(id: "OFF", expected: "S'éteint", command: ["type": "power", "on": false]),
        Step(id: "Rouge", expected: "Se rallume en rouge", command: ["type": "color", "r": 255, "g": 0, "b": 0]),
        Step(id: "Vert", expected: "Passe au vert", command: ["type": "color", "r": 0, "g": 255, "b": 0]),
        Step(id: "Bleu", expected: "Passe au bleu", command: ["type": "color", "r": 0, "g": 0, "b": 255]),
        Step(id: "Luminosité 10 %", expected: "Bleu très faible", command: ["type": "brightness", "value": 10]),
        Step(id: "Luminosité 100 %", expected: "Bleu au maximum", command: ["type": "brightness", "value": 100]),
        Step(id: "Blanc chaud", expected: "Blanc orangé", command: ["type": "white", "kelvin": 2000]),
        Step(id: "Blanc froid", expected: "Blanc bleuté", command: ["type": "white", "kelvin": 7000]),
    ]

    private func steps(_ driver: DriverInfo) -> [Step] {
        guard let effect = driver.effects.first else { return Self.steps }
        let id = JSONValue.number(Double(effect.id))
        return Self.steps + [
            Step(id: "\(effect.name), lent", expected: "Animation lente", command: ["type": "effect", "id": id, "speed": 5]),
            Step(id: "\(effect.name), rapide", expected: "Même animation, rapide", command: ["type": "effect", "id": id, "speed": 95]),
        ]
    }

    var body: some View {
        List {
            if let device = model.devices.device(id), let driver = model.devices.driver(device.driverID) {
                let link = model.bridge.links[id] ?? .disconnected
                Section {
                    LabeledContent("État", value: link.label)
                    LabeledContent("Pilote", value: driver.name)
                    Button("Faire clignoter") { Task { await blink() } }.disabled(link != .ready)
                }
                Section {
                    ForEach(steps(driver)) { step in row(step, driver).disabled(link != .ready) }
                } header: {
                    Text("Essais, dans l'ordre")
                } footer: {
                    Text("Touchez le nom pour envoyer, regardez l'appareil, puis indiquez si le résultat est celui attendu. « ? » : trame pas encore confirmée.")
                }
                Section("Rapport") {
                    TextField("Ce que vous avez observé", text: $note, axis: .vertical)
                    Button("Envoyer au Mac") { Task { await upload(device, driver) } }.disabled(results.isEmpty)
                    if let message { Text(message).foregroundStyle(.secondary) }
                }
            } else {
                Text("Appareil ou pilote introuvable")
            }
        }
        .themedBackground()
        .navigationTitle(model.devices.device(id)?.name ?? "Appareil")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ step: Step, _ driver: DriverInfo) -> some View {
        let unverified = step.command["type"]?.string.map(driver.unverifiedCommands.contains) ?? false
        return HStack {
            Button {
                send(step)
            } label: {
                VStack(alignment: .leading) {
                    Text(unverified ? "\(step.id) ?" : step.id)
                    Text(step.expected).font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if sent[step.id] != nil {
                verdict(step, true, "checkmark.circle", "Résultat attendu")
                verdict(step, false, "xmark.circle", "Autre résultat")
            }
        }
        .buttonStyle(.borderless)
    }

    private func verdict(_ step: Step, _ worked: Bool, _ symbol: String, _ label: String) -> some View {
        let selected = results[step.id] == worked
        return Button { results[step.id] = worked } label: {
            Image(systemName: selected ? "\(symbol).fill" : symbol)
                .font(.title2)
                .foregroundStyle(selected ? (worked ? .green : .red) : .secondary)
                .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel("\(step.id) : \(label)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func send(_ step: Step) {
        do {
            sent[step.id] = try model.devices.send(step.command, to: id).map(\.bytes.hex)
            message = nil
        } catch { message = error.localizedDescription }
    }

    private func blink() async {
        for on in [false, true, false, true] {
            _ = try? model.devices.send(["type": "power", "on": .bool(on)], to: id)
            try? await Task.sleep(for: .milliseconds(600))
        }
    }

    private func upload(_ device: SavedDevice, _ driver: DriverInfo) async {
        let report = Report(
            device: device, advertisement: model.bridge.discoveries[id], services: model.bridge.services[id] ?? [],
            coreSHA256: model.engine.activeSHA256, note: note,
            reactions: steps(driver).compactMap { step in
                results[step.id].map {
                    Report.Reaction(step: step.id, expected: step.expected, frames: sent[step.id] ?? [], worked: $0)
                }
            },
            log: model.log.entries.filter { $0.device == id }
        )
        do { message = "Enregistré sur le Mac : data/\(try await model.server.upload(report, to: "/api/re/export"))" }
        catch { message = error.localizedDescription }
    }
}
