import AppIntents
import SwiftUI

struct SettingsView: View {
    let model: AppModel
    var theme = ThemeManager()

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section("Apparence") {
                        Picker("Mode", selection: theme.$appearance) {
                            ForEach(ThemeAppearance.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                    Section {
                        Picker("Opacité du verre", selection: theme.$opacity) {
                            ForEach(GlassOpacity.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    } header: {
                        Text("Opacité du verre")
                    } footer: {
                        Text("S'applique aux commandes et aux cartes de LEDCore. Les barres d'onglets et de titre suivent le réglage Liquid Glass d'iOS.")
                    }
                    Section {
                        ForEach(ThemePalette.allCases) { palette in PaletteRow(palette: palette) }
                        Toggle(isOn: theme.$chameleon) {
                            Label("Caméléon / Live LED", systemImage: "eyedropper.halffull")
                        }
                    } header: {
                        Text("Palette")
                    } footer: {
                        Text("Caméléon : l'app prend la couleur de vos LED. La palette revient quand elles sont éteintes ou jouent un effet matériel.")
                    }
                    Section {
                        ShortcutsLink()
                    } header: {
                        Text("Raccourcis et Siri")
                    } footer: {
                        Text("Les actions LEDCore fonctionnent app fermée et iPhone verrouillé.")
                    }
                    ServerSection(server: model.server, engine: model.engine)
                    Section("Outils avancés") {
                        NavigationLink { LabView(model: model) } label: { Label("Labo Reverse Engineering", systemImage: "testtube.2") }
                        NavigationLink { ConsoleView(model: model) } label: { Label("Console de débogage", systemImage: "waveform.path.ecg") }
                    }
                }
                .themedRows()
            }
            .themedBackground()
            .navigationTitle("Réglages")
        }
    }
}

private struct PaletteRow: View {
    let palette: ThemePalette
    var theme = ThemeManager()

    var body: some View {
        let selected = theme.palette == palette
        Button { theme.palette = palette } label: {
            HStack(spacing: 12) {
                HStack(spacing: -8) {
                    Circle().fill(palette.colors.0.color).frame(width: 26)
                    Circle().fill(palette.colors.1.color).frame(width: 26)
                }
                .accessibilityHidden(true)
                Text(palette.label).foregroundStyle(Color.primary)
                Spacer()
                if selected { Image(systemName: "checkmark").fontWeight(.semibold).accessibilityHidden(true) }
            }
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ServerSection: View {
    @Bindable var server: HotReloadClient
    let engine: CoreEngine
    @State private var code = ""
    @State private var problem: String?

    var body: some View {
        Section {
            LabeledContent("État", value: label)
            LabeledContent("Cœur actif") {
                Text(engine.active.map { String($0.sha256.prefix(12)) } ?? "embarqué dans l'app").monospaced()
            }
            if let active = engine.active {
                LabeledContent("Compilé", value: Date(timeIntervalSince1970: Double(active.builtAt) / 1000).formatted(date: .abbreviated, time: .standard))
            }
            TextField("Adresse IP (vide = automatique)", text: $server.manualAddress)
                .keyboardType(.numbersAndPunctuation)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit { server.restart() }
            if server.pairing == nil {
                TextField("Code d'appairage", text: $code)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .monospaced()
                Button("Appairer") {
                    do {
                        try server.pair(code)
                        code = ""
                        problem = nil
                    } catch { problem = error.localizedDescription }
                }
                .disabled(code.isEmpty)
            } else {
                Button("Forcer la synchronisation", systemImage: "arrow.triangle.2.circlepath") { server.restart(force: true) }
                Button("Oublier ce Mac", systemImage: "trash", role: .destructive) { server.unpair() }
            }
            if let text = problem ?? engine.lastProblem ?? server.serverError {
                Label(text, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
        } header: {
            Text("Serveur Mac")
        } footer: {
            if server.pairing == nil { Text("Le code s'affiche dans le terminal du Mac au lancement de « npm start ».") }
        }
    }

    private var label: String {
        switch server.status {
        case .stopped: "Arrêté"
        case .notPaired: "Non appairé"
        case .searching: "Recherche…"
        case .connected(let host): "Connecté à \(host)"
        case .failed(let reason): reason
        }
    }
}
