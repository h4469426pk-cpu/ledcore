import SwiftUI

struct DriverDraft: Identifiable {
    let id = UUID()
    var file: DriverFile
    /// Créé ou importé : pas encore dans la base.
    var isNew: Bool
}

/// Fiche complète d'un pilote. Rien n'est enregistré tant que le code n'a pas réussi l'essai en sandbox.
struct DriverEditorView: View {
    let model: AppModel
    let draft: DriverDraft
    @State private var file: DriverFile
    @State private var checks: [DriverCheck] = []
    @State private var problem: String?
    @State private var isWorking = false
    @State private var isLeaving = false
    @State private var isResetting = false
    @Environment(\.dismiss) private var dismiss

    init(model: AppModel, draft: DriverDraft) {
        self.model = model
        self.draft = draft
        _file = State(initialValue: draft.file)
    }

    private var hasChanges: Bool { draft.isNew || file != draft.file }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if let problem = model.engine.problems[file.id], !draft.isNew {
                        Section { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
                    }
                    Section("Identité") {
                        field("Nom", $file.name)
                        field("Marque ou famille", $file.brand)
                        field("Auteur", $file.author)
                        field("Version", $file.version)
                    }
                    Section("Icône") { IconPicker(selection: $file.icon) }
                    Section {
                        TagEditor(tags: $file.keywords, prompt: "Ajouter un mot-clé")
                    } header: {
                        Text("Mots-clés de détection")
                    } footer: {
                        Text("Début du nom Bluetooth, ou d'un de ses mots : « LEDnet » reconnaît « LEDnetWF0200 ».")
                    }
                    Section {
                        TagEditor(tags: $file.serviceUUIDs, prompt: "Ajouter un UUID", isUUID: true)
                    } header: {
                        Text("Services annoncés (facultatif)")
                    } footer: {
                        Text("Suggère ce pilote si l'appareil annonce l'un de ces services.")
                    }
                    Section {
                        uuid("Service", $file.ble.service)
                        uuid("Écriture", $file.ble.write)
                        uuid("Notification", $file.ble.notify)
                        Picker("Mode d'écriture", selection: $file.ble.writeMode) { ForEach(DriverFile.WriteMode.allCases, id: \.self) { Text($0.label).tag($0) } }
                        LabeledContent("Intervalle (ms)") {
                            TextField("40", value: $file.ble.intervalMs, format: .number).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                        }
                    } header: {
                        Text("Paramètres Bluetooth")
                    } footer: {
                        Text("Seule l'écriture est obligatoire. Auto : avec réponse si l'appareil le permet. Intervalle : pause entre deux trames, de 5 à 2000 ms.")
                    }
                    if let formulas = file.formulas {
                        Section {
                            ForEach(formulas.functions) { function in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(function.label).font(.subheadline)
                                    Text(formulas[function]?.text ?? "").font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                                }
                            }
                            .onDelete { offsets in
                                for index in offsets { file.formulas?[formulas.functions[index]] = nil }
                                if file.formulas?.functions.isEmpty == true { file.formulas = nil }
                            }
                        } header: {
                            Text("Trames du Laboratoire")
                        } footer: {
                            Text("Elles passent avant les fonctions du code. Balayez pour en retirer une.")
                        }
                    }
                    Section {
                        NavigationLink { CodePage(code: $file.code) } label: {
                            LabeledContent { Text("\(file.code.split(separator: "\n", omittingEmptySubsequences: false).count) lignes") } label: { Label("Code JavaScript", systemImage: "curlybraces") }
                        }
                        Button("Tester sans enregistrer", systemImage: "checkmark.shield") { run { checks = try await model.engine.test(file) } }.disabled(isWorking)
                        if !checks.isEmpty {
                            DisclosureGroup("Essai réussi : \(checks.count) commandes") {
                                ForEach(checks, id: \.command) { check in
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(check.command).font(.subheadline)
                                        Text(check.frames.isEmpty ? "Aucune trame" : check.frames.joined(separator: "\n")).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                                    }
                                }
                            }
                        }
                    } header: {
                        Text("Protocole et commandes")
                    } footer: {
                        Text("L'essai exécute chaque commande à part, sans rien envoyer en Bluetooth.")
                    }
                    Section {
                        ShareLink("Exporter en JSON", export: file.export)
                        Button("Copier le JSON", systemImage: "doc.on.doc") { file.copy() }
                        if model.engine.isBuiltin(file.id), !draft.isNew, model.engine.isModified(draft.file) {
                            Button("Rétablir la version d'origine", systemImage: "arrow.counterclockwise", role: .destructive) { isResetting = true }
                                .confirmationDialog("Rétablir la version d'origine ?", isPresented: $isResetting, titleVisibility: .visible) {
                                    Button("Rétablir", role: .destructive) {
                                        run {
                                            try model.engine.resetBuiltins([file.id])
                                            finish()
                                        }
                                    }
                                }
                        }
                    }
                }
                .themedRows()
            }
            .themedBackground()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(draft.isNew ? "Nouveau pilote" : "Pilote")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer", systemImage: "xmark") { if hasChanges { isLeaving = true } else { dismiss() } }
                        .confirmationDialog("Abandonner les modifications ?", isPresented: $isLeaving, titleVisibility: .visible) {
                            Button("Abandonner", role: .destructive) { dismiss() }
                        }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isWorking { ProgressView() } else {
                        Button("Enregistrer", systemImage: "checkmark") {
                            run {
                                try await model.engine.save(file)
                                finish()
                            }
                        }
                        .disabled(!hasChanges)
                    }
                }
            }
            .alert("Pilote refusé", isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }) {} message: { Text(problem ?? "") }
        }
        .interactiveDismissDisabled(hasChanges)
        .onChange(of: file) { checks = [] }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        isWorking = true
        Task {
            do { try await work() } catch { problem = error.localizedDescription }
            isWorking = false
        }
    }

    private func finish() {
        model.devices.driversChanged()
        dismiss()
    }

    private func field(_ title: String, _ text: Binding<String>) -> some View {
        LabeledContent(title) { TextField(title, text: text, prompt: Text("À remplir")).multilineTextAlignment(.trailing).autocorrectionDisabled() }
    }

    private func uuid(_ title: String, _ text: Binding<String>) -> some View {
        LabeledContent(title) {
            TextField(title, text: text, prompt: Text("FFF3")).font(.body.monospaced()).multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.characters).autocorrectionDisabled()
        }
    }
}

/// Étiquettes à toucher pour les retirer, et un champ pour en ajouter.
private struct TagEditor: View {
    @Binding var tags: [String]
    let prompt: String
    var isUUID = false
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        if !tags.isEmpty {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: isUUID ? 130 : 110), alignment: .leading)], alignment: .leading, spacing: 8) {
                ForEach(tags, id: \.self) { tag in
                    Button { tags.removeAll { $0 == tag } } label: {
                        HStack(spacing: 6) {
                            Text(tag).lineLimit(1).truncationMode(.middle)
                            Image(systemName: "xmark").font(.caption2.weight(.bold))
                        }
                        .font(.subheadline)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(.primary.opacity(0.1), in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tag)
                    .accessibilityHint("Retirer")
                }
            }
            .padding(.vertical, 2)
        }
        HStack {
            TextField(prompt, text: $text).focused($isFocused).autocorrectionDisabled()
                .textInputAutocapitalization(isUUID ? .characters : .never)
                .submitLabel(.done)
                .onSubmit(add)
            Button("Ajouter", systemImage: "plus.circle.fill", action: add).labelStyle(.iconOnly).buttonStyle(.borderless)
                .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        // Un mot tapé puis oublié dans le champ compte quand même.
        .onChange(of: isFocused) { if !isFocused { add() } }
    }

    private func add() {
        tags = DriverFile.unique(tags + text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
        text = ""
    }
}

private struct CodePage: View {
    @Binding var code: String

    var body: some View {
        CodeEditor(text: $code)
            .background { ThemeBackground() }
            .navigationTitle("Code JavaScript")
            .navigationBarTitleDisplayMode(.inline)
    }
}

/// `TextEditor` remplacerait les guillemets droits par des guillemets typographiques, ce qui casse le code.
private struct CodeEditor: UIViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.smartInsertDeleteType = .no
        view.autocorrectionType = .no
        view.autocapitalizationType = .none
        view.spellCheckingType = .no
        view.keyboardType = .asciiCapable
        view.keyboardDismissMode = .interactive
        view.alwaysBounceVertical = true
        view.isFindInteractionEnabled = true
        view.textContainerInset = UIEdgeInsets(top: 12, left: 10, bottom: 12, right: 10)
        view.accessibilityLabel = "Code JavaScript"
        view.text = text
        Coordinator.highlight(view)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        guard view.text != text else { return }
        view.text = text
        Coordinator.highlight(view)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: CodeEditor
        init(_ parent: CodeEditor) { self.parent = parent }

        func textViewDidChange(_ view: UITextView) {
            parent.text = view.text
            // Accent en cours de composition : ne pas l'interrompre.
            if view.markedTextRange == nil { Self.highlight(view) }
        }

        private static let tokens = try! NSRegularExpression(pattern: #"""
            (//[^\n]*|/\*[\s\S]*?\*/)|('(?:\\.|[^'\\\n])*'|"(?:\\.|[^"\\\n])*"|`(?:\\.|[^`\\])*`)|\b(0x[0-9a-fA-F]+|\d[\d_.]*)\b|\b(const|let|var|function|return|if|else|for|of|in|while|switch|case|default|break|continue|throw|new|try|catch|typeof|null|undefined|true|false)\b
            """#)
        private static let colors: [UIColor] = [.secondaryLabel, .systemRed, .systemBlue, .systemPurple]

        static func highlight(_ view: UITextView) {
            let font = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .monospacedSystemFont(ofSize: 13, weight: .regular))
            let all = NSRange(location: 0, length: view.textStorage.length)
            view.textStorage.beginEditing()
            view.textStorage.setAttributes([.font: font, .foregroundColor: UIColor.label], range: all)
            tokens.enumerateMatches(in: view.text, range: all) { match, _, _ in
                guard let match, let group = (1...4).first(where: { match.range(at: $0).location != NSNotFound }) else { return }
                view.textStorage.addAttribute(.foregroundColor, value: colors[group - 1], range: match.range)
            }
            view.textStorage.endEditing()
            view.typingAttributes = [.font: font, .foregroundColor: UIColor.label]
        }
    }
}
