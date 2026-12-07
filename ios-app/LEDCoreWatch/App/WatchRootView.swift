import SwiftUI

struct WatchRootView: View {
    let model: AppModel

    var body: some View {
        NavigationStack {
            List(model.devices.devices) { device in
                let isOn = model.shortcuts.state(device).isOn
                Button {
                    Task { _ = try? await model.shortcuts.run([(device, [["type": "power", "on": .bool(!isOn)]])]) }
                } label: { LabeledContent(device.name, value: isOn ? "Allumé" : "Éteint") }
            }
            .navigationTitle("LEDCore")
        }
    }
}
