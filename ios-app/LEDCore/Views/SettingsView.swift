import AppIntents
import SwiftUI

struct SettingsView: View {
    let model: AppModel
    var theme = ThemeManager()

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        NavigationLink { AppearanceView() } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Changer l'apparence de l'application").fontWeight(.semibold)
                                    Text(summary).font(.caption).foregroundStyle(.secondary)
                                }
                            } icon: { Image(systemName: "paintpalette.fill") }
                            .padding(.vertical, 6)
                        }
                    }
                    Section {
                        NavigationLink { LiveActivityView(model: model) } label: {
                            LabeledContent { Text(model.activity.settings.isEnabled ? "Activée" : "Désactivée") } label: {
                                Label("Live Activity & Dynamic Island", systemImage: "platter.filled.top.iphone")
                            }
                        }
                    } footer: {
                        Text("Vos LED sur l'écran verrouillé et dans la Dynamic Island.")
                    }
                    Section {
                        NavigationLink { DriversView(model: model) } label: {
                            LabeledContent { Text("\(model.engine.library.count)") } label: { Label("Gérer les pilotes", systemImage: "cpu") }
                        }
                    } header: {
                        Text("Pilotes Bluetooth")
                    } footer: {
                        Text("Créez, modifiez et partagez les protocoles de vos LED. Tout reste sur l'iPhone.")
                    }
                    Section {
                        ShortcutsLink().frame(maxWidth: .infinity)
                    } header: {
                        Text("Raccourcis et Siri")
                    } footer: {
                        Text("Les actions LEDCore fonctionnent app fermée et iPhone verrouillé.")
                    }
                    Section("Outils avancés") {
                        NavigationLink { LabView(model: model) } label: { Label("Laboratoire", systemImage: "testtube.2") }
                        NavigationLink { ConsoleView(model: model) } label: { Label("Console de débogage", systemImage: "waveform.path.ecg") }
                    }
                    Section {
                        Link(destination: URL(string: "https://github.com/h4469426pk-cpu/ledcore")!) {
                            LabeledContent { Image(systemName: "arrow.up.right") } label: {
                                Label("Code source sur GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                            }
                        }
                    } footer: {
                        Text("LEDCore est un projet libre, sous licence GPL v3.")
                    }
                }
                .themedRows()
            }
            .themedBackground()
            .navigationTitle("Réglages")
        }
    }

    private var summary: String {
        [theme.appearance.label, theme.wave ? "RGB Wave" : theme.chameleon ? "Caméléon" : theme.palette.label].joined(separator: " · ")
    }
}
