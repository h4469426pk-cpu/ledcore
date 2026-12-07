import SwiftUI

/// Étape 4 : les trames trouvées deviennent les fonctions d'un pilote, nouveau ou existant.
struct ExportView: View {
    let model: AppModel
    @State private var problem: String?
    @State private var isWorking = false
    @State private var opened: DriverDraft?

    var body: some View {
        @Bindable var lab = model.lab
        List {
            Group {
                if let message = lab.message { Section { Text(message).font(.footnote) } }
                Section {
                    if lab.exports.isEmpty { Text("Ajoutez une formule du constructeur, une trame épinglée ou une réaction du fuzzer.").foregroundStyle(.secondary) }
                    ForEach($lab.exports) { ExportRow(lab: lab, item: $0) }.onDelete { lab.exports.remove(atOffsets: $0) }
                    AddMenu(lab: lab)
                } header: {
                    Text("Trames à enregistrer")
                } footer: {
                    Text("Une formule setColor suffit pour un pilote complet : blancs, luminosité et extinction s'en déduisent. Sinon, il faut au moins ON et OFF.")
                }
                DestinationSection(model: model)
                Section {
                    Button(action: save) {
                        Group { if isWorking { ProgressView() } else { Label("Enregistrer le pilote", systemImage: "checkmark") } }.frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .prominent()
                    .disabled(isWorking || !lab.exports.contains { $0.function != nil })
                } footer: {
                    Text("Toutes les commandes du pilote sont d'abord exécutées à part, sans rien envoyer.")
                }
                Section {
                    if let file = model.engine.library.first(where: { $0.id == lab.exportDriver }) {
                        Button("Ouvrir la fiche du pilote", systemImage: "doc.text") { opened = DriverDraft(file: file, isNew: false) }
                    }
                    if let id = lab.target, model.devices.device(id) != nil {
                        NavigationLink { TestBenchView(model: model, id: id) } label: { Label("Banc d'essai de l'appareil", systemImage: "checklist") }
                    }
                }
            }
            .themedRows()
        }
        .themedBackground()
        .sheet(item: $opened) { DriverEditorView(model: model, draft: $0) }
        .alert("Pilote non enregistré", isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }) {} message: { Text(problem ?? "") }
    }

    private func save() {
        isWorking = true
        Task {
            do { try await model.lab.saveDriver() } catch { problem = error.localizedDescription }
            isWorking = false
        }
    }
}

private struct ExportRow: View {
    let lab: LabModel
    @Binding var item: ExportItem

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(item.name).font(.headline)
            Text(item.tokens.text).font(.footnote.monospaced()).foregroundStyle(.secondary)
            Picker("Fonction", selection: $item.function) {
                Text("Ne pas enregistrer").tag(DriverFunction?.none)
                ForEach(DriverFunction.allCases) { Text($0.label).tag(DriverFunction?.some($0)) }
            }
            if item.function == .effect, item.problem == nil {
                HStack {
                    TextField("Nom de l'effet (facultatif)", text: $item.effect.name)
                    Stepper("n° \(item.effect.id)", value: $item.effect.id, in: 0...255).fixedSize()
                }
                .font(.subheadline)
            }
            if let problem = item.problem {
                Label(problem, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.red)
                Button("Compléter dans le constructeur") {
                    let tokens = item.tokens
                    lab.exports.removeAll { $0.id == item.id }
                    lab.edit(tokens)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct AddMenu: View {
    let lab: LabModel

    var body: some View {
        Menu("Ajouter une trame", systemImage: "plus") {
            Button("Formule du constructeur") { lab.export([ExportItem("Formule du constructeur", lab.tokens, effect: Int(lab.values.effect))]) }
                .disabled(lab.blocks.isEmpty)
            if !lab.reactions.isEmpty {
                Button("Réactions classées de la session") { lab.export(lab.sessionItems) }.disabled(lab.sessionItems.isEmpty)
            }
            if !lab.pinned.isEmpty {
                Section("Bibliothèque") { ForEach(lab.pinned) { frame in Button(frame.name) { lab.export([ExportItem(frame.name, frame.tokens)]) } } }
            }
        }
    }
}

private struct DestinationSection: View {
    let model: AppModel

    var body: some View {
        @Bindable var lab = model.lab
        Section {
            Picker("Enregistrer dans", selection: $lab.exportDriver) {
                Text("Nouveau pilote").tag(String?.none)
                ForEach(model.engine.library) { Text($0.name).tag(String?.some($0.id)) }
            }
            if let driver = model.engine.library.first(where: { $0.id == lab.exportDriver }) {
                let replaced = lab.exports.compactMap(\.function).uniqued
                if !replaced.isEmpty { LabeledContent("Remplacé", value: replaced.map(\.label).joined(separator: ", ")) }
                if let channel = lab.writeChannel, channel != driver.ble.write {
                    Label("Ce pilote écrit sur \(driver.ble.write), vos essais sur \(channel).", systemImage: "exclamationmark.triangle").font(.footnote)
                }
            } else {
                LabeledContent("Nom") { TextField("Nom", text: $lab.exportName, prompt: Text(lab.targetName ?? "Nouveau pilote")).multilineTextAlignment(.trailing) }
                if let file = try? lab.newDriver() {
                    LabeledContent("Service", value: file.ble.service.isEmpty ? "inconnu" : file.ble.service)
                    LabeledContent("Écriture", value: file.ble.write)
                    LabeledContent("Notification", value: file.ble.notify.isEmpty ? "aucune" : file.ble.notify)
                    if let keyword = file.keywords.first { LabeledContent("Reconnu par", value: keyword) }
                } else {
                    Label("Choisissez un appareil et son canal d'écriture dans « Explorer ».", systemImage: "exclamationmark.triangle").font(.footnote)
                }
                if lab.pairable != nil { Toggle("Ajouter l'appareil à Pilotage", isOn: $lab.pairsTarget) }
            }
        } header: {
            Text("Destination")
        } footer: {
            if let id = lab.exportDriver {
                Text(model.engine.isBuiltin(id) ? "Les autres fonctions restent celles du pilote. La version d'origine se rétablit depuis sa fiche." : "Les autres fonctions restent celles du pilote.")
            }
        }
    }
}
