import SwiftUI

struct EffectsPanel: View {
    let model: AppModel
    @State private var speed = 50.0

    private var lighting: LightingController { model.lighting }
    /// Les numéros d'effets diffèrent d'un modèle à l'autre : un bloc par pilote présent dans le groupe.
    private var drivers: [DriverInfo] {
        let used = Set(lighting.targets.map(\.driverID))
        return model.engine.drivers.filter { used.contains($0.id) && $0.commands.contains("effect") }
    }

    var body: some View {
        VStack(spacing: 16) {
            LabeledSlider(title: "Vitesse", value: Binding { speed } set: { setSpeed($0) }, range: 1...100).card()
            VStack(alignment: .leading, spacing: 12) {
                Text("Effets synchronisés").font(.headline)
                Text("Calculés par l'iPhone, identiques sur tous les modèles. Ils s'arrêtent quand l'app passe en arrière-plan.")
                    .font(.footnote).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130))], spacing: 10) {
                    ForEach(model.engine.effects) { effect in
                        EffectButton(name: effect.name, selected: lighting.running?.effect.id == effect.id) {
                            if lighting.running?.effect.id == effect.id { lighting.stopEffect() } else { lighting.start(effect, speed: speed) }
                        }
                    }
                }
            }
            .card()
            ForEach(drivers) { driver in HardwareEffects(driver: driver, lighting: lighting, speed: speed) }
        }
        .onAppear {
            if let running = lighting.running { speed = running.speed }
            else if case .effect(_, let value) = lighting.leader.look { speed = value }
        }
    }

    private func setSpeed(_ value: Double) {
        speed = value
        if lighting.running != nil { return lighting.setSpeed(value) }
        // Chaque modèle garde son propre effet, seule la vitesse change.
        for driver in drivers {
            let look = lighting.ready.first { $0.driverID == driver.id }.map { LightState($0.state).look }
            switch look {
            case .effect(let id, _):
                lighting.send(["type": "effect", "id": .number(Double(id)), "speed": .number(value.rounded())], driverID: driver.id)
            case .candle: lighting.send(["type": "candle", "speed": .number(value.rounded())], driverID: driver.id)
            default: break
            }
        }
    }
}

private struct HardwareEffects: View {
    let driver: DriverInfo
    let lighting: LightingController
    let speed: Double
    @State private var number = 1

    private var look: LightState.Look? {
        guard lighting.running == nil else { return nil }
        return lighting.targets.first { $0.driverID == driver.id }.map { LightState($0.state).look }
    }
    private var current: Int? { if case .effect(let id, _) = look { id } else { nil } }
    private var isCandle: Bool { if case .candle = look { true } else { false } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(driver.name).font(.headline)
            Text("Joués par l'appareil lui-même, même sans iPhone.").font(.footnote).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130))], spacing: 10) {
                if driver.commands.contains("candle") {
                    EffectButton(name: "Bougie", selected: isCandle) {
                        lighting.send(["type": "candle", "speed": .number(speed.rounded())], driverID: driver.id)
                    }
                }
                ForEach(driver.effects, id: \.id) { effect in
                    EffectButton(name: effect.name, selected: current == effect.id) { play(effect.id) }
                }
            }
            // Pilote dont la liste est incomplète : parcourir les numéros.
            if let first = driver.effectIdRange.first, let last = driver.effectIdRange.last, last - first >= driver.effects.count {
                Stepper(value: Binding { number } set: { number = $0; play($0) }, in: first...last) {
                    Text("Effet n° \(number)").monospacedDigit()
                }
            }
        }
        .card()
        .onAppear { if let current { number = current } }
    }

    private func play(_ id: Int) {
        lighting.send(["type": "effect", "id": .number(Double(id)), "speed": .number(speed.rounded())], driverID: driver.id)
    }
}

struct EffectButton: View {
    let name: String
    let selected: Bool
    let action: () -> Void
    var theme = ThemeManager()

    var body: some View {
        Button(action: action) {
            Text(name)
                .font(.subheadline.weight(.medium))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 8)
                .foregroundStyle(selected ? theme.onAccent : .primary)
                .background(selected ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.primary.opacity(0.08)), in: .rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct ScenesPanel: View {
    let lighting: LightingController
    @State private var naming = false
    @State private var name = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 12) {
                ForEach(LightScene.presets + lighting.scenes) { scene in
                    Button { lighting.activate(scene) } label: {
                        VStack(spacing: 8) {
                            Image(systemName: scene.symbol).font(.title2).frame(height: 28)
                            Text(scene.name).font(.subheadline).lineLimit(2).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity, minHeight: 84)
                        .background(.primary.opacity(0.08), in: .rect(cornerRadius: 18))
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        if !scene.devices.isEmpty {
                            Button("Supprimer", systemImage: "trash", role: .destructive) { lighting.deleteScene(scene.id) }
                        }
                    }
                }
            }
            Button("Enregistrer l'état actuel", systemImage: "plus") {
                name = ""
                naming = true
            }
            .disabled(lighting.targets.isEmpty)
            if !lighting.scenes.isEmpty {
                Text("Appui long sur une de vos scènes pour la supprimer.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .card()
        .alert("Nouvelle scène", isPresented: $naming) {
            TextField("Nom", text: $name)
            Button("Enregistrer") { lighting.saveScene(named: name.isEmpty ? "Scène \(lighting.scenes.count + 1)" : name) }
            Button("Annuler", role: .cancel) {}
        }
    }
}
