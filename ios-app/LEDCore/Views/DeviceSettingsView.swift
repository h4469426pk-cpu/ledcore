import SwiftUI

/// Fiche d'un appareil appairé.
struct DeviceSettingsView: View {
    let model: AppModel
    let id: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var confirming = false
    @State private var problem: String?

    var body: some View {
        Form {
            if let device = model.devices.device(id) { Group { sections(device) }.themedRows() }
        }
        .themedBackground()
        .navigationTitle(model.devices.device(id)?.name ?? "Appareil")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { name = model.devices.device(id)?.name ?? "" }
        .onDisappear { model.devices.rename(id, to: name) }
        .task {
            while !Task.isCancelled {
                model.bridge.refreshRSSI()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    @ViewBuilder private func sections(_ device: SavedDevice) -> some View {
        let link = model.bridge.links[id] ?? .disconnected, driver = model.devices.driver(device.driverID)
        Section {
            TextField("Nom", text: $name).submitLabel(.done).onSubmit { model.devices.rename(id, to: name) }
        } header: {
            Text("Nom dans l'app")
        } footer: {
            Text("Change seulement dans LEDCore : le nom Bluetooth de l'appareil reste le même.")
        }
        Section("Icône") { IconPicker(selection: Binding { model.devices.icon(device) } set: { model.devices.setIcon(id, $0) }) }
        CalibrationSection(model: model, device: device)
        Section {
            LabeledContent("État", value: link.label)
            LabeledContent("Signal") { SignalLabel(rssi: model.devices.signal(id)) }
            Button("Faire clignoter", systemImage: "lightbulb.max") { Task { await model.devices.blink(id) } }.disabled(link != .ready)
            if link != .ready { Button("Reconnecter", systemImage: "arrow.clockwise") { model.devices.connect(device) } }
        }
        Section("Horloge interne") {
            LabeledContent("État", value: model.devices.clock(device).label)
            Button("Synchroniser l'horloge maintenant", systemImage: "clock.arrow.circlepath") { problem = model.devices.syncClocks([device]) }
                .disabled(link != .ready)
            if let problem { Text(problem).font(.footnote).foregroundStyle(.red) }
        }
        Section("Informations techniques") {
            LabeledContent("Pilote", value: driver?.name ?? device.driverID)
            if let hardwareName = device.hardwareName { LabeledContent("Nom Bluetooth", value: hardwareName) }
            if let mac = device.mac { LabeledContent("Adresse MAC") { Text(mac).monospaced() } }
            VStack(alignment: .leading, spacing: 4) {
                Text("UUID")
                Text(id.uuidString).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
        Section {
            Button("Dissocier l'appareil", systemImage: "trash", role: .destructive) { confirming = true }
                .confirmationDialog("Dissocier « \(device.name) » ?", isPresented: $confirming, titleVisibility: .visible) {
                    Button("Dissocier", role: .destructive) {
                        model.devices.remove(id)
                        dismiss()
                    }
                } message: {
                    Text("Il quitte l'app et ses groupes. Les horaires enregistrés dans sa mémoire continuent de s'exécuter.")
                }
        }
    }
}

/// Accord des couleurs d'une lampe avec les autres : dans sa fiche, et à la fin de l'appairage.
struct CalibrationSection: View {
    let model: AppModel
    let device: SavedDevice

    var body: some View {
        let gains = device.calibration ?? Self.neutral
        Section {
            channel("Rouge", \.r, .red, gains)
            channel("Vert", \.g, .green, gains)
            channel("Bleu", \.b, .blue, gains)
            Button("Réinitialiser", systemImage: "arrow.uturn.backward") { model.devices.setCalibration(device.id, nil) }
                .disabled(device.calibration == nil)
        } header: {
            Text("Accord des couleurs")
        } footer: {
            Text("Pour que cette lampe rende les mêmes couleurs que les autres, même avec un autre pilote : mettez-les toutes dans le même blanc, puis baissez ici le canal en trop. Corrige les couleurs, les blancs mélangés et les effets de l'app, pas les effets intégrés à l'appareil ni ses LED blanches.")
        }
    }

    private static let neutral = RGBColor(r: 100, g: 100, b: 100)

    private func channel(_ title: String, _ key: WritableKeyPath<RGBColor, Double>, _ tint: Color, _ gains: RGBColor) -> some View {
        let value = Binding { gains[keyPath: key] } set: { (value: Double) in
            var next = gains
            next[keyPath: key] = value.rounded()
            model.devices.setCalibration(device.id, next == Self.neutral ? nil : next)
        }
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text("\(Int(gains[keyPath: key])) %").monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: value, in: 0...100) { Text(title) }.tint(tint)
        }
    }
}
