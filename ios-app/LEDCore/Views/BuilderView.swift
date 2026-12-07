import SwiftUI

/// Étape 2 : une trame composée bloc par bloc, essayée en direct avec des curseurs.
struct BuilderView: View {
    let model: AppModel
    @State private var selection: UUID?

    var body: some View {
        @Bindable var lab = model.lab
        List {
            Group {
                LabNotice(lab: lab)
                Section {
                    BlockGrid(lab: lab, selection: $selection)
                    BlockPalette(lab: lab, selection: $selection)
                } header: {
                    Text("Trame, \(lab.blocks.count) octets")
                } footer: {
                    if let problem = lab.previewProblem { Text(problem).foregroundStyle(.red) } else {
                        Text("Touchez un bloc pour le modifier. Un nouveau bloc se place après celui qui est choisi.")
                    }
                }
                if let index = lab.blocks.firstIndex(where: { $0.id == selection }) {
                    // Identité liée au bloc : les champs de saisie repartent de sa valeur.
                    BlockInspector(lab: lab, index: index, selection: $selection).id(selection)
                }
                TestSection(lab: lab)
                Section {
                    Button("Enregistrer dans un pilote", systemImage: "square.and.arrow.down.on.square") {
                        lab.export([ExportItem("Formule du constructeur", lab.tokens, effect: Int(lab.values.effect))])
                    }
                    .disabled(lab.blocks.isEmpty || lab.previewProblem != nil)
                    Button("Chercher d'autres valeurs au fuzzer", systemImage: "dice") { Task { await lab.fuzzBuilt() } }
                        .disabled(lab.blocks.isEmpty || lab.previewProblem != nil)
                }
                LibrarySection(model: model)
            }
            .themedRows()
        }
        .themedBackground()
        .onAppear { lab.refresh() }
        .onDisappear { lab.isLive = false }
    }
}

extension FrameToken {
    var color: Color {
        switch self {
        case .byte: .gray
        case .variable(.r): .red
        case .variable(.g): .green
        case .variable(.b): .blue
        case .variable(.brightness), .variable(.brightness255): .yellow
        case .variable(.speed), .variable(.speed255): .orange
        case .variable(.effect): .pink
        case .variable(.seq): .purple
        case .checksum: .teal
        }
    }
    var label: String {
        switch self {
        case .byte(let byte): "Octet fixe \(String(format: "0x%02X", byte))"
        case .variable(let variable): variable.label
        case .checksum(let settings): "Checksum \(settings.kind.label)"
        }
    }
}

private struct BlockGrid: View {
    let lab: LabModel
    @Binding var selection: UUID?

    var body: some View {
        let preview = lab.preview.count == lab.blocks.count ? lab.preview : []
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 58), spacing: 8)], spacing: 8) {
            ForEach(Array(lab.blocks.enumerated()), id: \.element.id) { index, block in
                let isSelected = selection == block.id
                let value = preview.isEmpty ? "··" : String(format: "%02X", preview[index])
                Button { selection = isSelected ? nil : block.id } label: {
                    VStack(spacing: 1) {
                        Text(isFixed(block.token) ? "\(index)" : block.token.short).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
                        Text(value).font(.callout.monospaced().weight(.semibold))
                    }
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(block.token.color.opacity(isFixed(block.token) ? 0.18 : 0.38), in: .rect(cornerRadius: 14))
                    .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.primary, lineWidth: isSelected ? 2.5 : 0) }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Bloc \(index), \(block.token.label), vaut \(value)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
        .animation(.snappy, value: lab.blocks.map(\.id))
    }

    private func isFixed(_ token: FrameToken) -> Bool { if case .byte = token { true } else { false } }
}

private struct BlockPalette: View {
    let lab: LabModel
    @Binding var selection: UUID?

    private static let choices: [(String, FrameToken)] = [
        ("Octet", .byte(0x00)), ("R", .variable(.r)), ("G", .variable(.g)), ("B", .variable(.b)),
        ("Lum 0-100", .variable(.brightness)), ("Lum 0-255", .variable(.brightness255)),
        ("Vitesse 0-100", .variable(.speed)), ("Vitesse 0-255", .variable(.speed255)), ("Effet", .variable(.effect)), ("Compteur", .variable(.seq)),
        ("Checksum", .checksum(ChecksumSettings(kind: .sum))), ("Début 7E", .byte(0x7e)), ("Fin EF", .byte(0xef)),
    ]

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Self.choices, id: \.0) { name, token in
                    Button { add(token) } label: {
                        Label(name, systemImage: "plus").font(.subheadline.weight(.medium))
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(token.color.opacity(0.25), in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Ajouter \(token.label)")
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func add(_ token: FrameToken) {
        let block = LabModel.Block(token: token)
        let index = lab.blocks.firstIndex { $0.id == selection }.map { $0 + 1 } ?? lab.blocks.count
        lab.blocks.insert(block, at: index)
        selection = block.id
    }
}

private struct BlockInspector: View {
    let lab: LabModel
    let index: Int
    @Binding var selection: UUID?

    var body: some View {
        let token = lab.blocks[index].token, id = lab.blocks[index].id
        Section("Bloc \(index) : \(token.label)") {
            switch token {
            case .byte(let byte):
                ByteField(title: "Valeur hexadécimale", value: Binding { byte } set: { replace(id, .byte($0)) })
            case .variable(let variable):
                Picker("Variable", selection: Binding { variable } set: { replace(id, .variable($0)) }) {
                    ForEach(FrameToken.Variable.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            case .checksum(let settings):
                // Il ne peut couvrir que les blocs placés avant lui.
                ChecksumEditor(settings: Binding { settings } set: { replace(id, .checksum($0)) }, length: index, isBlock: true)
            }
            HStack {
                Button("Vers la gauche", systemImage: "arrow.left") { lab.blocks.swapAt(index, index - 1) }.disabled(index == 0)
                Button("Vers la droite", systemImage: "arrow.right") { lab.blocks.swapAt(index, index + 1) }.disabled(index == lab.blocks.count - 1)
                Spacer()
                Button("Dupliquer", systemImage: "plus.square.on.square") {
                    let copy = LabModel.Block(token: token)
                    lab.blocks.insert(copy, at: index + 1)
                    selection = copy.id
                }
                Button("Supprimer le bloc", systemImage: "trash", role: .destructive) {
                    selection = nil
                    lab.blocks.remove(at: index)
                }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
    }

    private func replace(_ id: UUID, _ token: FrameToken) {
        if let index = lab.blocks.firstIndex(where: { $0.id == id }), lab.blocks[index].token != token { lab.blocks[index].token = token }
    }
}

private struct TestSection: View {
    @Bindable var lab: LabModel

    var body: some View {
        let tokens = lab.tokens
        Section {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 10).fill(RGBColor(r: lab.values.r, g: lab.values.g, b: lab.values.b).color)
                    .frame(width: 44, height: 44)
                    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.2)) }
                    .accessibilityHidden(true)
                Text(lab.preview.hex).font(.callout.monospaced()).textSelection(.enabled)
            }
            LabeledSlider(title: "Rouge", value: $lab.values.r, range: 0...255, unit: "").tint(.red).disabled(!tokens.uses(.r))
            LabeledSlider(title: "Vert", value: $lab.values.g, range: 0...255, unit: "").tint(.green).disabled(!tokens.uses(.g))
            LabeledSlider(title: "Bleu", value: $lab.values.b, range: 0...255, unit: "").tint(.blue).disabled(!tokens.uses(.b))
            LabeledSlider(title: "Luminosité", value: $lab.values.brightness, range: 1...100).disabled(!tokens.uses(.brightness, .brightness255))
            if tokens.uses(.speed, .speed255) { LabeledSlider(title: "Vitesse", value: $lab.values.speed, range: 1...100) }
            if tokens.uses(.effect) { LabeledSlider(title: "Numéro d'effet", value: $lab.values.effect, range: 0...255, unit: "") }
            Toggle("Envoyer en direct", isOn: $lab.isLive).disabled(!lab.canSend)
            Button { Task { await lab.send() } } label: { Label("Envoyer une fois", systemImage: "paperplane.fill").frame(maxWidth: .infinity, minHeight: 32) }
                .prominent()
                .disabled(!lab.canSend || lab.previewProblem != nil)
        } header: {
            Text("Essai sur la LED")
        } footer: {
            Text("En direct, chaque mouvement d'un curseur part vers le canal \(lab.writeChannel ?? "choisi"). Un curseur grisé n'a pas de bloc dans la trame.")
        }
    }
}

private struct LibrarySection: View {
    let model: AppModel
    @State private var isNaming = false
    @State private var isTyping = false
    @State private var text = ""

    var body: some View {
        let lab = model.lab
        Section {
            Button("Épingler cette trame", systemImage: "pin") {
                text = ""
                isNaming = true
            }
            .disabled(lab.blocks.isEmpty)
            .alert("Épingler la trame", isPresented: $isNaming) {
                TextField("Nom", text: $text)
                Button("Épingler") { lab.pin(named: text.isEmpty ? lab.tokens.text : text) }
                Button("Annuler", role: .cancel) {}
            }
            Button("Partir d'une trame hexadécimale", systemImage: "keyboard") {
                text = ""
                isTyping = true
            }
            .alert("Trame hexadécimale", isPresented: $isTyping) {
                TextField("7e 00 05 03 ff 00 00 00 ef", text: $text).autocorrectionDisabled().textInputAutocapitalization(.never)
                Button("Remplacer") {
                    if let bytes = [UInt8](hex: text), bytes.count <= 512 { lab.edit(bytes.map(FrameToken.byte)) } else { lab.message = "Trame hexadécimale invalide." }
                }
                Button("Annuler", role: .cancel) {}
            } message: { Text("Chaque octet devient un bloc.") }
            let drivers = model.engine.library.filter { $0.formulas != nil }
            if !drivers.isEmpty {
                Menu("Reprendre une formule d'un pilote", systemImage: "cpu") {
                    ForEach(drivers) { driver in
                        Section(driver.name) {
                            ForEach(driver.formulas?.functions ?? []) { function in
                                Button(function.label) { lab.edit(driver.formulas?[function] ?? []) }
                            }
                        }
                    }
                }
            }
            ForEach(lab.pinned) { frame in
                Button { lab.edit(frame.tokens) } label: {
                    VStack(alignment: .leading) {
                        Text(frame.name)
                        Text(frame.tokens.text).font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .tint(.primary)
            }
            .onDelete { offsets in offsets.map { lab.pinned[$0].id }.forEach(lab.unpin) }
        } header: {
            Text("Bibliothèque")
        }
    }
}
