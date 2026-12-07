import Foundation

/// Horaire gardé par l'appareil, tel que le cœur JS le décrit. Voir `Schedule` dans types.ts.
nonisolated struct DeviceSchedule: Codable, Equatable, Identifiable, Sendable {
    struct Action: Codable, Equatable, Sendable {
        var kind: String
        var r: Double?
        var g: Double?
        var b: Double?
        var brightness: Double?
        var id: Double?
        var speed: Double?

        var color: RGBColor? { if let r, let g, let b { RGBColor(r: r, g: g, b: b) } else { nil } }
    }
    /// nil : pas encore enregistré.
    var slot: Int?
    var enabled = true
    var hour: Int
    var minute: Int
    /// Bit 0 = lundi … bit 6 = dimanche. 0 = une seule fois.
    var days: Int
    var date: String?
    var action: Action
    var id: Int { slot ?? -1 }

    var time: String { String(format: "%02d:%02d", hour, minute) }

    /// Jours de la semaine dans la langue de l'iPhone, lundi en premier.
    static func dayName(_ bit: Int, short: Bool = false) -> String {
        let calendar = Calendar.current
        return (short ? calendar.veryShortStandaloneWeekdaySymbols : calendar.shortStandaloneWeekdaySymbols)[(bit + 1) % 7]
    }

    var recurrence: String {
        switch days {
        case 0: date.map { "Une fois, le \($0.split(separator: "-").reversed().joined(separator: "/"))" } ?? "Une fois"
        case 0x7f: "Tous les jours"
        case 0x1f: "En semaine"
        case 0x60: "Le week-end"
        default: (0..<7).filter { days & 1 << $0 != 0 }.map { Self.dayName($0) }.joined(separator: ", ")
        }
    }

    func summary(_ driver: DriverInfo?) -> String {
        switch action.kind {
        case "on": "Allumer"
        case "off": "Éteindre"
        case "color": "Couleur, \(Int(action.brightness ?? 100)) %"
        case "effect": driver?.effects.first { Double($0.id) == action.id }?.name ?? "Effet n° \(Int(action.id ?? 0))"
        default: "Action d'une autre app"
        }
    }
}

/// Horloge et horaires lus dans l'état tenu par le cœur.
nonisolated struct DeviceClock: Equatable, Sendable {
    var setAt: Date?
    var driftSeconds: Int?
    /// nil : mémoire de l'appareil pas encore lue.
    var schedules: [DeviceSchedule]?
    var confirmed: Bool

    init(_ state: JSONValue?) {
        setAt = state?["clock"]?["setAt"]?.number.map { Date(timeIntervalSince1970: $0 / 1000) }
        driftSeconds = state?["clock"]?["driftSeconds"]?.number.map { Int($0) }
        schedules = state?["schedules"]?.decoded([DeviceSchedule].self)
        confirmed = state?["schedulesConfirmed"]?.bool ?? false
    }

    var label: String {
        guard let setAt else { return "Jamais synchronisée" }
        if let driftSeconds {
            return abs(driftSeconds) <= 2 ? "À l'heure" : "Décalée de \(driftSeconds.formatted(.number.sign(strategy: .always()))) s"
        }
        return "Heure envoyée \(Calendar.current.isDateInToday(setAt) ? "à" : "le") \(setAt.formatted(date: Calendar.current.isDateInToday(setAt) ? .omitted : .abbreviated, time: .shortened))"
    }
}

extension DeviceController {
    func clock(_ device: SavedDevice) -> DeviceClock { DeviceClock(device.state) }

    /// Envoie la même commande à plusieurs appareils et renvoie les refus, un par ligne.
    func sendAll(_ command: JSONValue, to targets: [SavedDevice]) -> String? {
        let problems = targets.compactMap { device -> String? in
            do {
                try send(command, to: device.id)
                return nil
            } catch { return "\(device.name) : \(error.localizedDescription)" }
        }
        return problems.isEmpty ? nil : problems.joined(separator: "\n")
    }

    func syncClocks(_ targets: [SavedDevice]) -> String? { sendAll(["type": "syncClock", "now": Self.now], to: targets) }

    func store(_ schedule: DeviceSchedule, on targets: [SavedDevice]) -> String? {
        guard let data = try? JSONEncoder().encode(schedule), let json = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            return "Horaire invalide"
        }
        return sendAll(["type": "setSchedule", "now": Self.now, "schedule": json], to: targets)
    }
}
