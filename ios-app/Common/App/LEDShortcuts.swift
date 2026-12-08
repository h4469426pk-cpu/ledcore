import AppIntents

/// Phrases Siri, sur iPhone comme sur la montre.
struct LEDShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SetLEDPowerIntent(on: true), phrases: ["Allume les LED avec \(.applicationName)", "Allume \(.applicationName)"],
            shortTitle: "Allumer", systemImageName: "lightbulb.led.fill"
        )
        AppShortcut(
            intent: SetLEDPowerIntent(on: false), phrases: ["Éteins les LED avec \(.applicationName)", "Éteins \(.applicationName)"],
            shortTitle: "Éteindre", systemImageName: "lightbulb.slash"
        )
        AppShortcut(
            intent: SetLEDColorIntent(), phrases: ["Mets \(.applicationName) en \(\.$color)", "Change la couleur de \(.applicationName)"],
            shortTitle: "Couleur", systemImageName: "paintpalette.fill"
        )
        AppShortcut(
            intent: SetLEDBrightnessIntent(), phrases: ["Règle la luminosité de \(.applicationName)"],
            shortTitle: "Luminosité", systemImageName: "sun.max.fill"
        )
        AppShortcut(
            intent: ActivateLEDSceneIntent(), phrases: ["Active \(\.$scene) avec \(.applicationName)", "Active une scène \(.applicationName)"],
            shortTitle: "Scène ou effet", systemImageName: "sparkles"
        )
    }
}
