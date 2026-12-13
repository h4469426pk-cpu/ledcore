import SwiftUI

/// Choix du protocole d'un appareil détecté, puis clignotement pour vérifier que c'est le bon.
struct ProtocolPickerSheet: View {
    let model: AppModel
    let discovery: Discovery
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            if let device = model.devices.device(discovery.id) {
                PairedStep(model: model, device: device) { dismiss() }
            } else {
                ProtocolList(model: model, discovery: model.bridge.discoveries[discovery.id] ?? discovery)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler", systemImage: "xmark") { dismiss() } } }
            }
        }
    }
}

private struct ProtocolList: View {
    let model: AppModel
    let discovery: Discovery
    @State private var search = ""
    @State private var selection: String?

    var body: some View {
        let recommended = model.engine.matches(discovery)
        let found = model.engine.library.filter { driver in model.devices.driver(driver.id) != nil && driver.answers(search) }
        let first = recommended.compactMap { match in found.first { $0.id == match.driverId } }
        let others = found.filter { driver in !first.contains { $0.id == driver.id } }
        List {
            Group {
                Section {
                    LabeledContent("Nom Bluetooth", value: discovery.name ?? "Sans nom")
                    LabeledContent("Signal") { SignalLabel(rssi: discovery.rssi) }
                    LabeledContent("UUID annoncés") {
                        Text(discovery.serviceUUIDs.isEmpty ? "Aucun" : discovery.serviceUUIDs.joined(separator: "\n")).font(.callout.monospaced()).textSelection(.enabled)
                    }
                }
                if !first.isEmpty {
                    Section("Protocole recommandé") {
                        ForEach(first) { driver in
                            let certain = recommended.first { $0.driverId == driver.id }?.confidence == "certain"
                            row(driver, badge: certain ? "Recommandé" : "Possible")
                        }
                    }
                }
                if !others.isEmpty { Section(first.isEmpty ? "Tous les protocoles" : "Autres protocoles") { ForEach(others) { row($0, badge: nil) } } }
                if found.isEmpty { Text("Aucun protocole ne correspond à « \(search) ».").foregroundStyle(.secondary) }
            }
            .themedRows()
        }
        .themedBackground()
        .navigationTitle("Choisir le protocole")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Nom, marque ou mot-clé")
        .autocorrectionDisabled()
        .safeAreaBar(edge: .bottom) {
            VStack(spacing: 8) {
                Button { if let selection { model.devices.add(discovery, driverID: selection) } } label: {
                    Text("Appairer et faire clignoter").frame(maxWidth: .infinity)
                }
                .prominent()
                .controlSize(.large)
                .disabled(selection == nil)
                Text("Deux clignotements : vous saurez si c'est le vôtre ou celui du voisin.").font(.footnote).multilineTextAlignment(.center)
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
        .onAppear { if selection == nil { selection = recommended.first?.driverId } }
    }

    private func row(_ driver: DriverFile, badge: String?) -> some View {
        let selected = selection == driver.id
        return Button { selection = driver.id } label: {
            HStack(spacing: 12) {
                DriverLabel(driver: driver, badge: badge, detail: driver.keywords.joined(separator: ", "))
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Icône, nom, marque et badge d'un pilote.
struct DriverLabel: View {
    let driver: DriverFile
    let badge: String?
    var warns = false
    let detail: String
    var theme = ThemeManager()

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: driver.icon).font(.title3).frame(width: 32).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(driver.name)
                if let badge {
                    Text(badge).font(.caption2.weight(.semibold)).padding(.horizontal, 8).padding(.vertical, 2)
                        .foregroundStyle(warns ? .white : theme.onAccent)
                        .background(warns ? Color(red: 0.75, green: 0.1, blue: 0.1) : theme.accent, in: .capsule)
                }
                ForEach([driver.brand, detail].filter { !$0.isEmpty }, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension DriverFile {
    /// Recherche par nom, marque ou mot-clé, sans tenir compte des majuscules ni des accents.
    func answers(_ search: String) -> Bool {
        let search = search.trimmingCharacters(in: .whitespaces)
        return search.isEmpty || ([name, brand] + keywords).contains { $0.localizedStandardContains(search) }
    }
}

private struct PairedStep: View {
    let model: AppModel
    let device: SavedDevice
    let close: () -> Void
    @State private var name = ""
    @State private var icon = ""
    @State private var blinking = false
    @State private var calibrating = false

    var body: some View {
        let link = model.bridge.links[device.id] ?? .disconnected
        Form {
            Group {
                Section {
                    LabeledContent("État", value: blinking ? "Clignote…" : link.label)
                    LabeledContent("Protocole", value: model.devices.driver(device.driverID)?.name ?? device.driverID)
                    Button("Faire clignoter", systemImage: "lightbulb.max") { Task { await blink() } }.disabled(link != .ready || blinking)
                    Button("Essayer un autre protocole", systemImage: "arrow.uturn.backward") { model.devices.remove(device.id) }
                    Button("Ce n'est pas le bon appareil", systemImage: "xmark", role: .destructive) {
                        model.devices.remove(device.id)
                        close()
                    }
                }
                Section("Nom dans l'app") { TextField("Nom", text: $name) }
                Section("Icône") { IconPicker(selection: $icon) }
            }
            .themedRows()
        }
        .themedBackground()
        .navigationTitle("Appairer")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Terminer", systemImage: "checkmark") {
                    model.devices.rename(device.id, to: name)
                    model.devices.setIcon(device.id, icon)
                    // Seule, une lampe n'a personne à qui ressembler.
                    if model.devices.devices.count > 1 { calibrating = true } else { close() }
                }
            }
        }
        .navigationDestination(isPresented: $calibrating) { CalibrationStep(model: model, id: device.id, close: close) }
        .onAppear {
            name = device.name
            icon = model.devices.icon(device)
        }
        .task(id: link == .ready) { if link == .ready { await blink() } }
    }

    private func blink() async {
        blinking = true
        await model.devices.blink(device.id)
        blinking = false
    }
}

/// Dernière étape de l'appairage, qu'on peut remettre à plus tard : le réglage reste dans la fiche de la lampe.
private struct CalibrationStep: View {
    let model: AppModel
    let id: UUID
    let close: () -> Void

    var body: some View {
        let device = model.devices.device(id)
        Form {
            if let device {
                Group {
                    Section {
                        Text("Si « \(device.name) » ne rend pas les mêmes couleurs que vos autres lampes, accordez-la maintenant. Vous pourrez aussi le faire plus tard depuis sa fiche.")
                    }
                    CalibrationSection(model: model, device: device)
                }
                .themedRows()
            }
        }
        .themedBackground()
        .navigationTitle("Accorder les couleurs")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if device?.calibration == nil {
                    Button("Plus tard") { close() }
                } else {
                    Button("Terminer", systemImage: "checkmark") { close() }
                }
            }
        }
    }
}
