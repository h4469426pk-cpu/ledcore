import SwiftUI
import WatchKit

/// Les horaires enregistrés dans les LED dépendent de leur horloge.
struct ClockView: View {
    let model: AppModel
    let id: UUID

    var body: some View {
        let light = model.lights.first { $0.id == id }
        let devices = (light?.devices ?? []).filter { model.devices.driver($0.driverID)?.commands.contains("syncClock") == true }
        List {
            Group {
                ForEach(devices) { device in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(device.name).font(.headline)
                        Text(DeviceClock(device.state).label).font(.caption2)
                    }
                    .accessibilityElement(children: .combine)
                }
                if devices.isEmpty { Text("Pas d'horloge sur ce modèle.") } else {
                    Button("Synchroniser l'horloge", systemImage: "clock.arrow.2.circlepath") {
                        WKInterfaceDevice.current().play(.click)
                        model.sender.send([["type": "syncClock", "now": DeviceController.now]], to: devices)
                    }
                }
                if let problem = light.flatMap(model.sender.problem) { Text(problem).font(.caption2).foregroundStyle(.orange) }
            }
            .themedRows()
        }
        .themedTitle("Horloge")
    }
}
