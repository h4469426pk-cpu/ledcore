import SwiftUI

/// Horloge et horaires gardés dans la mémoire des appareils.
struct SchedulePanel: View {
    let model: AppModel
    let target: HomeTarget
    @State private var problem: String?
    @State private var editing: Draft?

    struct Draft: Identifiable {
        let id = UUID()
        var schedule: DeviceSchedule
        var devices: [SavedDevice]
    }

    var body: some View {
        let members = model.home.members(target), ready = members.filter { model.bridge.links[$0.id] == .ready }
        VStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Horloge interne").font(.headline)
                ForEach(members) { device in
                    LabeledContent(members.count > 1 ? device.name : "État", value: model.devices.clock(device).label).font(.subheadline)
                }
                Button { problem = model.devices.syncClocks(ready) } label: {
                    Label(members.count > 1 ? "Synchroniser toutes les horloges" : "Synchroniser l'horloge maintenant", systemImage: "clock.arrow.circlepath")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(ready.isEmpty)
                Text("Remise à l'heure automatiquement à chaque connexion.").font(.footnote).foregroundStyle(.secondary)
            }
            .card()
            if let problem { Label(problem, systemImage: "exclamationmark.triangle").font(.footnote).card() }
            if members.count > 1 {
                Button { add(to: ready) } label: { Label("Ajouter un horaire à tout le groupe", systemImage: "plus").frame(maxWidth: .infinity, minHeight: 32) }
                    .prominent()
                    .disabled(ready.isEmpty)
            }
            ForEach(members) { device in
                DeviceSchedules(model: model, device: device, title: members.count > 1 ? device.name : "Programmations", problem: $problem) {
                    if let schedule = $0 { editing = Draft(schedule: schedule, devices: [device]) } else { add(to: [device]) }
                }
            }
        }
        .sheet(item: $editing) { ScheduleEditor(model: model, draft: $0, groupProblem: $problem) }
    }

    private func add(to devices: [SavedDevice]) {
        editing = Draft(schedule: DeviceSchedule(hour: 7, minute: 0, days: 0x7f, action: .init(kind: "on")), devices: devices)
    }
}

private struct DeviceSchedules: View {
    let model: AppModel
    let device: SavedDevice
    let title: String
    @Binding var problem: String?
    /// nil : nouvel horaire.
    let edit: (DeviceSchedule?) -> Void
    @State private var confirming = false

    var body: some View {
        let driver = model.devices.driver(device.driverID), clock = model.devices.clock(device)
        let online = model.bridge.links[device.id] == .ready
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                if let support = driver?.schedules {
                    Text("\(clock.schedules?.count ?? 0) sur \(support.slots)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                    if support.readable {
                        Button("Relire", systemImage: "arrow.clockwise") { send(["type": "readSchedules"]) }
                            .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44).disabled(!online)
                    }
                }
            }
            if let support = driver?.schedules {
                ForEach(clock.schedules ?? []) { schedule in
                    row(schedule, driver).disabled(!online)
                    Divider()
                }
                Text(note(clock, support)).font(.footnote).foregroundStyle(.secondary)
                if driver?.unverifiedCommands.contains("setSchedule") == true {
                    Label("Format pas encore confirmé sur cet appareil : vérifiez que l'horaire se déclenche.", systemImage: "questionmark.circle").font(.footnote)
                }
                HStack {
                    Button("Ajouter un horaire", systemImage: "plus") { edit(nil) }
                        .disabled(!online || support.readable && clock.schedules == nil || (clock.schedules?.count ?? 0) >= support.slots)
                    Spacer()
                    Button("Tout effacer", role: .destructive) { confirming = true }
                        .disabled(!online || clock.confirmed && clock.schedules?.isEmpty == true)
                        .confirmationDialog("Effacer tous les horaires de « \(device.name) » ?", isPresented: $confirming, titleVisibility: .visible) {
                            Button("Tout effacer", role: .destructive) { send(["type": "resetSchedules"]) }
                        } message: {
                            Text("Y compris ceux créés avec une autre app ou la télécommande.")
                        }
                }
                .font(.subheadline)
            } else {
                Text("Le cœur actif ne gère pas les horaires de cet appareil.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .card()
    }

    private func note(_ clock: DeviceClock, _ support: DriverInfo.Schedules) -> String {
        if !support.readable { return "Cet appareil ne permet pas de relire sa mémoire : seuls les horaires envoyés par LEDCore s'affichent." }
        if clock.schedules == nil { return "Mémoire pas encore lue." }
        if !clock.confirmed { return "En attente de confirmation par l'appareil." }
        return clock.schedules!.isEmpty ? "Aucun horaire dans la mémoire de l'appareil." : "Lus dans la mémoire de l'appareil. Ils s'exécutent même iPhone éteint."
    }

    private func row(_ schedule: DeviceSchedule, _ driver: DriverInfo?) -> some View {
        HStack(spacing: 12) {
            Button { edit(schedule) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(schedule.time).font(.title2.weight(.medium)).monospacedDigit()
                    HStack(spacing: 6) {
                        if let color = schedule.action.color {
                            Circle().fill(color.color).stroke(.primary.opacity(0.2)).frame(width: 12, height: 12).accessibilityHidden(true)
                        }
                        Text("\(schedule.summary(driver)) · \(schedule.recurrence)").font(.subheadline)
                    }
                }
                .opacity(schedule.enabled ? 1 : 0.6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Modifier")
            Toggle("Actif, \(schedule.time)", isOn: Binding { schedule.enabled } set: { enabled in
                var next = schedule
                next.enabled = enabled
                problem = model.devices.store(next, on: [device])
            })
            .labelsHidden()
        }
    }

    private func send(_ command: JSONValue) { problem = model.devices.sendAll(command, to: [device]) }
}

private struct ScheduleEditor: View {
    let model: AppModel
    let draft: SchedulePanel.Draft
    @Binding var groupProblem: String?
    @Environment(\.dismiss) private var dismiss
    @State private var schedule: DeviceSchedule
    @State private var hsv: HSVColor
    @State private var problem: String?
    var theme = ThemeManager()

    init(model: AppModel, draft: SchedulePanel.Draft, groupProblem: Binding<String?>) {
        self.model = model
        _groupProblem = groupProblem
        self.draft = draft
        _schedule = State(initialValue: draft.schedule)
        _hsv = State(initialValue: HSVColor(draft.schedule.action.color ?? RGBColor(r: 255, g: 110, b: 0)))
    }

    private var drivers: [DriverInfo] { Set(draft.devices.map(\.driverID)).compactMap(model.devices.driver) }
    private var once: Bool { drivers.allSatisfy { $0.schedules?.once == true } }
    /// Ce que tous les appareils visés savent faire. Les numéros d'effets n'ont de sens que pour un seul modèle.
    private var actions: [String] {
        let names = ["on", "off", "color", "effect"].filter { kind in
            drivers.allSatisfy { $0.schedules?.actions.contains(kind) == true } && (kind != "effect" || drivers.count == 1)
        }
        return names.contains(draft.schedule.action.kind) ? names : names + [draft.schedule.action.kind]
    }
    private static let labels = ["on": "Allumer", "off": "Éteindre", "color": "Couleur", "effect": "Effet", "other": "Inchangée"]

    private var time: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: schedule.hour, minute: schedule.minute, second: 0, of: .now) ?? .now
        } set: {
            schedule.hour = Calendar.current.component(.hour, from: $0)
            schedule.minute = Calendar.current.component(.minute, from: $0)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        DatePicker("Heure", selection: time, displayedComponents: .hourAndMinute).datePickerStyle(.wheel).labelsHidden()
                            .frame(maxWidth: .infinity)
                        HStack(spacing: 4) { ForEach(0..<7, id: \.self) { day($0) } }.buttonStyle(.plain)
                    } footer: {
                        if schedule.days == 0 { Text(once ? "Aucun jour choisi : une seule fois, à la prochaine occurrence." : "Choisissez au moins un jour.") }
                        else { Text(schedule.recurrence) }
                    }
                    Section("Action") {
                        Picker("Action", selection: $schedule.action.kind) { ForEach(actions, id: \.self) { Text(Self.labels[$0] ?? $0).tag($0) } }
                            .pickerStyle(.segmented).labelsHidden()
                        if schedule.action.kind == "color" {
                            ColorWheel(hue: $hsv.h, saturation: $hsv.s).frame(maxWidth: 220).frame(maxWidth: .infinity).padding(.vertical, 8)
                            LabeledSlider(title: "Luminosité", value: value(\.brightness, 100), range: 1...100)
                        }
                        if schedule.action.kind == "effect", let effects = drivers.first?.effects {
                            Picker("Effet", selection: value(\.id, Double(effects.first?.id ?? 0))) { ForEach(effects, id: \.id) { Text($0.name).tag(Double($0.id)) } }
                            LabeledSlider(title: "Vitesse", value: value(\.speed, 50), range: 1...100)
                        }
                    }
                    if draft.devices.count > 1 { Section("Appareils") { ForEach(draft.devices) { Text($0.name) } } }
                    if let problem { Text(problem).foregroundStyle(.red) }
                    if let slot = draft.schedule.slot {
                        Button("Supprimer l'horaire", systemImage: "trash", role: .destructive) {
                            finish(model.devices.sendAll(["type": "deleteSchedule", "slot": .number(Double(slot))], to: draft.devices))
                        }
                    }
                }
                .themedRows()
            }
            .themedBackground()
            .navigationTitle(draft.schedule.slot == nil ? "Nouvel horaire" : "Modifier l'horaire")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer", systemImage: "checkmark", action: save).disabled(schedule.days == 0 && !once)
                }
            }
        }
    }

    private func day(_ bit: Int) -> some View {
        let selected = schedule.days & 1 << bit != 0
        return Button { schedule.days ^= 1 << bit } label: {
            Text(DeviceSchedule.dayName(bit, short: true)).font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(selected ? theme.onAccent : .primary)
                .background(selected ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.primary.opacity(0.08)), in: .circle)
        }
        .accessibilityLabel(DeviceSchedule.dayName(bit))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func value(_ key: WritableKeyPath<DeviceSchedule.Action, Double?>, _ standard: Double) -> Binding<Double> {
        Binding { schedule.action[keyPath: key] ?? standard } set: { schedule.action[keyPath: key] = $0.rounded() }
    }

    private func save() {
        var action = DeviceSchedule.Action(kind: schedule.action.kind)
        if action.kind == "color" {
            let rgb = HSVColor(h: hsv.h, s: hsv.s, v: 1).rgb
            (action.r, action.g, action.b, action.brightness) = (rgb.r, rgb.g, rgb.b, schedule.action.brightness ?? 100)
        }
        if action.kind == "effect" {
            (action.id, action.speed) = (schedule.action.id ?? Double(drivers.first?.effects.first?.id ?? 0), schedule.action.speed ?? 50)
        }
        schedule.action = action
        finish(model.devices.store(schedule, on: draft.devices))
    }

    private func finish(_ refusal: String?) {
        // Groupe : les autres membres ont déjà l'horaire, un second essai le créerait en double.
        if draft.devices.count > 1 { groupProblem = refusal } else { problem = refusal }
        if refusal == nil || draft.devices.count > 1 { dismiss() }
    }
}
