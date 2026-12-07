import SwiftUI

/// Réglages de la Live Activity, sous un aperçu fait des mêmes vues.
struct LiveActivityView: View {
    let model: AppModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        @Bindable var activity = model.activity
        Form {
            Group {
                Section {
                    Toggle("Afficher la Live Activity", isOn: $activity.settings.isEnabled)
                    if activity.settings.isEnabled {
                        Toggle("Démarrage automatique", isOn: $activity.settings.isAutomatic)
                        if activity.settings.isAutomatic {
                            Picker("Fermeture", selection: $activity.settings.closeDelay) {
                                Text("Immédiate").tag(0)
                                ForEach([1, 5, 15, 60], id: \.self) { Text($0 == 60 ? "Après 1 h" : "Après \($0) min").tag($0) }
                            }
                        }
                        if !activity.isRunning, activity.isAllowed { Button("Afficher maintenant") { activity.restart() } }
                    }
                    if !activity.isAllowed {
                        Label("Les activités en direct sont désactivées pour LEDCore.", systemImage: "exclamationmark.triangle")
                        Button("Ouvrir les réglages d'iOS") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
                    } else if let problem = activity.problem {
                        Text(problem).font(.footnote).foregroundStyle(.red)
                    }
                } header: {
                    Text("Activation")
                } footer: {
                    Text("Automatique : paraît quand LEDCore, un widget ou un raccourci allume une LED, et se ferme quand toutes sont éteintes. La Dynamic Island se vide dès l'extinction ; le délai vaut pour l'écran verrouillé. iOS arrête toute activité après 8 h.")
                }
                Section("Contenu") {
                    Picker("Élément principal", selection: $activity.settings.main) {
                        Text("Automatique").tag(UUID?.none)
                        ForEach(model.lights.lights) { Label($0.name, systemImage: $0.icon).tag(Optional($0.id)) }
                    }
                    NavigationLink { SlotPicker(model: model) } label: {
                        LabeledContent("Appareils et groupes", value: activity.settings.slots.map { "\($0.count)" } ?? "Automatique")
                    }
                    NavigationLink { SwatchPicker(model: model) } label: {
                        LabeledContent("Pastilles", value: activity.settings.swatches.map { "\($0.count)" } ?? "Automatique")
                    }
                }
                Section {
                    Picker("Style", selection: $activity.settings.style) { ForEach(LiveActivitySettings.Style.allCases) { Text($0.label).tag($0) } }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    Picker("Densité", selection: $activity.settings.density) { ForEach(LiveActivitySettings.Density.allCases) { Text($0.label).tag($0) } }
                        .pickerStyle(.segmented)
                } header: {
                    Text("Écran verrouillé")
                } footer: {
                    Text("Compacte : marche et arrêt. Standard : avec la luminosité. Complète : avec les pastilles. iOS n'active les boutons qu'une fois l'iPhone déverrouillé, par exemple par Face ID.")
                }
                Section {
                    Picker("Dynamic Island", selection: $activity.settings.island) { ForEach(LiveActivitySettings.Island.allCases) { Text($0.label).tag($0) } }
                        .pickerStyle(.segmented)
                    Picker("Liseré", selection: $activity.settings.tint) { ForEach(LiveActivitySettings.Tint.allCases) { Text($0.label).tag($0) } }
                } header: {
                    Text("Dynamic Island")
                } footer: {
                    Text("Invisible : la pilule reste vide, un peu plus large qu'au repos. Un appui long l'ouvre toujours.")
                }
            }
            .themedRows()
        }
        .themedBackground()
        .safeAreaInset(edge: .top, spacing: 0) { ActivityPreview(state: model.activityState).padding(.horizontal).padding(.bottom, 8) }
        .navigationTitle("Live Activity & Dynamic Island")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ActivityPreview: View {
    let state: ActivityState
    @State private var isExpanded = false

    var body: some View {
        VStack(spacing: 10) {
            Picker("Aperçu", selection: $isExpanded) {
                Text("Écran verrouillé").tag(false)
                Text("Île étendue").tag(true)
            }
            .pickerStyle(.segmented)
            Group {
                if isExpanded { island } else { lockScreen }
            }
            // Un aperçu ne commande pas les LED.
            .allowsHitTesting(false)
            .frame(height: 212, alignment: .top)
        }
        .padding(12)
        .background {
            LinearGradient(colors: [.indigo, .purple, .orange], startPoint: .topLeading, endPoint: .bottomTrailing)
                .clipShape(.rect(cornerRadius: 28))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Aperçu de la Live Activity")
    }

    private var lockScreen: some View {
        VStack(spacing: 14) {
            HStack {
                IslandLeading(state: state)
                Spacer()
                IslandTrailing(state: state)
            }
            .padding(.horizontal, 12)
            .frame(width: state.look.island == .full ? 230 : state.look.island == .dot ? 170 : 130, height: 36)
            .background(.black, in: .capsule)
            .environment(\.colorScheme, .dark)
            LockScreenView(state: state)
                .background {
                    let shape = RoundedRectangle(cornerRadius: 24)
                    if state.look.style == .glass { shape.fill(.ultraThinMaterial) } else if let tint = state.look.backgroundTint { shape.fill(tint) }
                }
        }
    }

    private var island: some View {
        VStack(spacing: 8) {
            if let main = state.main {
                HStack(spacing: 10) {
                    MasterToggle(state: state, item: main, size: 40)
                    ActivityTitle(item: main)
                    Spacer(minLength: 4)
                    BrightnessButtons(state: state, item: main, showsValue: false)
                }
            }
            IslandBottom(state: state)
        }
        .padding(18)
        .background(.black, in: .rect(cornerRadius: 40))
        .overlay { if let keyline = state.look.keyline { RoundedRectangle(cornerRadius: 40).strokeBorder(keyline.color.opacity(0.6)) } }
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(...DynamicTypeSize.large)
    }
}

// MARK: Choix multiples, dans l'ordre des touchers

private struct SlotPicker: View {
    let model: AppModel

    var body: some View {
        @Bindable var activity = model.activity
        ChoiceList(choices: $activity.settings.slots, sections: [
            ("Groupes", model.lights.lights.filter { $0.members != nil }.map(choice)), ("Appareils", model.lights.lights.filter { $0.members == nil }.map(choice)),
        ], footer: "Automatique : les premières tuiles de Pilotage. L'élément principal a déjà son bouton et n'est pas répété.")
        .navigationTitle("Appareils et groupes")
    }

    private func choice(_ light: SharedLights.Light) -> ChoiceList<UUID>.Choice { .init(id: light.id, name: light.name, symbol: light.icon) }
}

private struct SwatchPicker: View {
    let model: AppModel

    var body: some View {
        @Bindable var activity = model.activity
        let favorites = model.lighting.favorites.map { String($0.hex.dropFirst()) }.uniqued
        ChoiceList(choices: $activity.settings.swatches, sections: [
            ("Couleurs favorites", favorites.compactMap(choice)),
            ("Couleurs", LEDColorEntity.presets.map(\.id).filter { !favorites.contains($0) }.compactMap(choice)),
            ("Scènes", (model.lighting.scenes + LightScene.presets).compactMap { choice("scene:\($0.id.uuidString)") }),
        ], footer: "Automatique : vos couleurs favorites d'abord. Elles agissent sur l'élément principal. Une scène animée garde une couleur fixe quand LEDCore n'est pas à l'écran.")
        .navigationTitle("Pastilles")
    }

    private func choice(_ id: String) -> ChoiceList<String>.Choice? {
        model.swatch(id).map { .init(id: $0.id, name: $0.name, symbol: $0.symbol ?? "circle.fill", color: $0.color) }
    }
}

private struct ChoiceList<ID: Hashable>: View {
    struct Choice: Identifiable {
        var id: ID
        var name: String
        var symbol: String
        var color: RGBColor?
    }
    /// nil : automatique.
    @Binding var choices: [ID]?
    let sections: [(title: String, choices: [Choice])]
    let footer: String

    /// Sans les éléments supprimés depuis, qui prendraient une place.
    private var chosen: [ID] {
        let known = Set(sections.flatMap { $0.choices.map(\.id) })
        return (choices ?? []).filter(known.contains)
    }

    var body: some View {
        Form {
            Group {
                Section {
                    Toggle("Automatique", isOn: Binding { choices == nil } set: { choices = $0 ? nil : [] })
                } footer: {
                    Text("\(footer) \(LiveActivitySettings.slotCount) au plus.")
                }
                if choices != nil {
                    ForEach(sections.filter { !$0.choices.isEmpty }, id: \.title) { section in
                        Section(section.title) { ForEach(section.choices) { row($0) } }
                    }
                }
            }
            .themedRows()
        }
        .themedBackground()
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ choice: Choice) -> some View {
        let position = chosen.firstIndex(of: choice.id)
        return Button {
            choices = position == nil ? chosen + [choice.id] : chosen.filter { $0 != choice.id }
        } label: {
            HStack {
                Label {
                    Text(choice.name).foregroundStyle(Color.primary)
                } icon: {
                    Image(systemName: choice.symbol).foregroundStyle(choice.color.map { AnyShapeStyle($0.color) } ?? AnyShapeStyle(.tint))
                }
                Spacer()
                if let position { Image(systemName: "\(position + 1).circle.fill").accessibilityLabel("Position \(position + 1)") }
            }
        }
        .disabled(position == nil && chosen.count >= LiveActivitySettings.slotCount)
        .accessibilityAddTraits(position == nil ? [] : .isSelected)
    }
}
