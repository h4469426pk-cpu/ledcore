import SwiftUI

/// Atelier de création de pilotes, en quatre étapes : observer, composer, chercher, enregistrer.
struct LabView: View {
    let model: AppModel

    var body: some View {
        @Bindable var lab = model.lab
        Group {
            switch lab.page {
            case .explore: ExplorerView(model: model)
            case .build: BuilderView(model: model)
            case .fuzz: FuzzerView(model: model)
            case .export: ExportView(model: model)
            }
        }
        .safeAreaBar(edge: .top) {
            Picker("Étape", selection: $lab.page) { ForEach(LabModel.Page.allCases) { Text($0.rawValue).tag($0) } }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.bottom, 8)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Laboratoire")
        .navigationSubtitle(lab.targetName.map { "\($0) · \(lab.link.label)" } ?? "Aucun appareil")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
    }
}

/// Rappelle où choisir l'appareil ou le canal, sans quoi rien ne peut partir.
struct LabNotice: View {
    let lab: LabModel

    var body: some View {
        if !lab.canSend {
            Section {
                Label(
                    lab.target == nil ? "Aucun appareil choisi." : lab.link != .ready ? "Appareil non connecté." : "Aucun canal d'écriture choisi.",
                    systemImage: "antenna.radiowaves.left.and.right.slash"
                )
                Button("Ouvrir « Explorer »") { lab.page = .explore }
            }
        }
        if let message = lab.message { Section { Text(message).font(.footnote).textSelection(.enabled) } }
    }
}

struct HexField: View {
    let title: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField(title, text: $text, axis: .vertical)
                .font(.body.monospaced())
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
            let count = [UInt8](hex: text)?.count
            Text(count.map { "\($0) octets" } ?? "Hexadécimal invalide").font(.caption).foregroundStyle(count == nil ? .red : .secondary)
        }
    }
}

/// Un octet saisi en hexadécimal.
struct ByteField: View {
    let title: String
    @Binding var value: UInt8
    @State private var text = ""

    var body: some View {
        LabeledContent(title) {
            TextField(title, text: $text)
                .font(.body.monospaced())
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .frame(maxWidth: 80)
        }
        .onAppear { text = String(format: "%02x", value) }
        .onChange(of: text) { _, text in if let byte = UInt8(text, radix: 16) { value = byte } }
    }
}

struct ChecksumEditor: View {
    @Binding var settings: ChecksumSettings
    let length: Int
    /// Bloc du constructeur : sa place dans la trame est celle du checksum.
    var isBlock = false
    @State private var draft = ""

    var body: some View {
        Picker("Checksum", selection: $settings.kind) { ForEach(ChecksumSettings.Kind.allCases.filter { !isBlock || $0 != .none }) { Text($0.label).tag($0) } }
        if settings.kind != .none {
            Stepper("À partir de l'octet \(settings.from)", value: $settings.from, in: 0...max(0, length - 1))
            if !isBlock {
                Toggle("Remplacer un octet existant", isOn: Binding { settings.at != nil } set: { settings.at = $0 ? max(0, length - 1) : nil })
                if let at = settings.at {
                    Stepper("Octet remplacé : \(at)", value: Binding { at } set: { settings.at = $0 }, in: 0...max(0, length - 1))
                }
            }
        }
        if settings.kind == .crc8 {
            ByteField(title: "Polynôme", value: $settings.poly)
            ByteField(title: "Valeur initiale", value: $settings.initial)
            ByteField(title: "XOR final", value: $settings.xorOut)
            Toggle("Bits inversés", isOn: $settings.reflected)
        }
        if settings.kind == .custom {
            // Exécuté seulement sur demande : un script à moitié tapé pourrait boucler sans fin.
            TextField("return bytes[1] ^ 0x55", text: $draft, axis: .vertical)
                .font(.callout.monospaced())
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .onAppear { draft = settings.source }
                .onChange(of: settings.source) { _, source in draft = source }
            Button("Appliquer le script") { settings.source = draft }.disabled(draft == settings.source)
        }
    }
}

extension Sequence where Element: Hashable {
    /// Sans doublons, dans l'ordre d'origine.
    var uniqued: [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
