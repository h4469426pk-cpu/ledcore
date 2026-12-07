import SwiftUI
import UniformTypeIdentifiers

/// Base locale des pilotes : liste, création, import et remise à zéro.
struct DriversView: View {
    let model: AppModel
    @State private var draft: DriverDraft?
    @State private var duplicate: DriverFile?
    @State private var deleting: DriverFile?
    @State private var resetting = false
    @State private var picking = false
    @State private var problem: String?

    var body: some View {
        List {
            Group {
                Section {
                    ForEach(model.engine.library) { driver in
                        Button { draft = DriverDraft(file: driver, isNew: false) } label: {
                            HStack {
                                DriverRow(model: model, driver: driver)
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .swipeActions {
                            if !model.engine.isBuiltin(driver.id) { Button("Supprimer", systemImage: "trash") { deleting = driver }.tint(.red) }
                        }
                        .contextMenu {
                            ShareLink("Exporter en JSON", export: driver.export)
                            Button("Copier le JSON", systemImage: "doc.on.doc") { driver.copy() }
                            if !model.engine.isBuiltin(driver.id) {
                                Button("Supprimer", systemImage: "trash", role: .destructive) { deleting = driver }
                            }
                        }
                    }
                } footer: {
                    Text("Touchez un pilote pour le modifier ou le partager.")
                }
                Section {
                    Button("Nouveau pilote", systemImage: "plus") { draft = DriverDraft(file: DriverFile(), isNew: true) }
                    Button("Importer un pilote (JSON)", systemImage: "square.and.arrow.down") { picking = true }
                    LabeledContent("Depuis le presse-papiers") {
                        PasteButton(payloadType: String.self) { texts in
                            Task { @MainActor in if let text = texts.first { open(Data(text.utf8)) } }
                        }
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                    }
                } header: {
                    Text("Ajouter")
                } footer: {
                    Text("Un pilote importé s'ouvre d'abord dans l'éditeur : rien n'est installé avant que vous l'enregistriez.")
                }
                Section {
                    Button("Réinitialiser les pilotes par défaut", systemImage: "arrow.counterclockwise", role: .destructive) { resetting = true }
                        .confirmationDialog("Réinitialiser les pilotes par défaut ?", isPresented: $resetting, titleVisibility: .visible) {
                            Button("Réinitialiser", role: .destructive) { attempt { try model.engine.resetBuiltins() } }
                        } message: {
                            Text("Vos modifications des pilotes intégrés seront perdues. Vos pilotes personnels ne changent pas.")
                        }
                }
            }
            .themedRows()
        }
        .themedBackground()
        .navigationTitle("Pilotes Bluetooth")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $draft) { DriverEditorView(model: model, draft: $0) }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json, .plainText]) { result in
            do {
                let url = try result.get(), scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                open(try Data(contentsOf: url))
            } catch { problem = error.localizedDescription }
        }
        .confirmationDialog(
            "« \(duplicate?.name ?? "") » est déjà dans la base", isPresented: Binding { duplicate != nil } set: { if !$0 { duplicate = nil } },
            titleVisibility: .visible, presenting: duplicate
        ) { file in
            Button("Remplacer") { draft = DriverDraft(file: file, isNew: true) }
            Button("Garder les deux") {
                var copy = file
                copy.id = DriverFile.newID()
                copy.name += " (copie)"
                draft = DriverDraft(file: copy, isNew: true)
            }
        }
        .alert("Supprimer « \(deleting?.name ?? "") » ?", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } }, presenting: deleting) { driver in
            Button("Supprimer", role: .destructive) { attempt { try model.engine.delete(driver.id) } }
            Button("Annuler", role: .cancel) {}
        } message: { driver in
            let count = model.devices.count(driver.id)
            Text(count == 0 ? "Aucun appareil ne l'utilise." : "\(count) appareil\(count > 1 ? "s" : "") ne pourr\(count > 1 ? "ont" : "a") plus être piloté\(count > 1 ? "s" : "").")
        }
        .alert("Impossible de continuer", isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }) {} message: { Text(problem ?? "") }
    }

    private func open(_ data: Data) {
        do {
            let file = try DriverFile.read(data)
            if model.engine.library.contains(where: { $0.id == file.id }) { duplicate = file } else { draft = DriverDraft(file: file, isNew: true) }
        } catch { problem = error.localizedDescription }
    }

    private func attempt(_ change: () throws -> Void) {
        do {
            try change()
            model.devices.driversChanged()
        } catch { problem = error.localizedDescription }
    }
}

private struct DriverRow: View {
    let model: AppModel
    let driver: DriverFile

    var body: some View {
        let faulty = model.engine.problems[driver.id] != nil, count = model.devices.count(driver.id)
        DriverLabel(
            driver: driver,
            badge: faulty ? "En erreur" : model.engine.isModified(driver) ? "Intégré, modifié" : model.engine.isBuiltin(driver.id) ? "Intégré" : "Personnel",
            warns: faulty,
            detail: [count == 0 ? "Aucun appareil" : "\(count) appareil\(count > 1 ? "s" : "")", driver.keywords.joined(separator: ", ")]
                .filter { !$0.isEmpty }.joined(separator: " · ")
        )
    }
}

extension DeviceController {
    /// Appareils appairés avec ce pilote.
    func count(_ driverID: String) -> Int { devices.count { $0.driverID == driverID } }
}

extension DriverFile {
    var export: JSONExport { JSONExport(name: name.replacing("/", with: "-")) { try json() } }
    func copy() { UIPasteboard.general.string = (try? json()).map { String(decoding: $0, as: UTF8.self) } }
}
