import Foundation
import Observation

nonisolated struct ChecksumSettings: Codable, Equatable, Sendable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case none, sum, xor, crc8, custom
        var id: Self { self }
        var label: String {
            switch self {
            case .none: "Aucun"
            case .sum: "Modulo 256"
            case .xor: "XOR"
            case .crc8: "CRC-8"
            case .custom: "JS personnalisé"
            }
        }
    }
    var kind = Kind.none
    /// Premier octet couvert.
    var from = 0
    /// Octet remplacé ; nil = ajouté à la fin.
    var at: Int?
    var poly: UInt8 = 0x07
    var initial: UInt8 = 0
    var xorOut: UInt8 = 0
    var reflected = false
    var source = "return bytes.reduce((a, b) => a + b, 0)"

    var json: JSONValue {
        var algorithm: [String: JSONValue] = ["kind": .string(kind.rawValue)]
        if kind == .crc8 {
            algorithm["poly"] = .number(Double(poly))
            algorithm["init"] = .number(Double(initial))
            algorithm["xorOut"] = .number(Double(xorOut))
            algorithm["reflected"] = .bool(reflected)
        }
        if kind == .custom { algorithm["source"] = .string(source) }
        var config: [String: JSONValue] = ["algorithm": .object(algorithm), "from": .number(Double(from))]
        if let at { config["at"] = .number(Double(at)) }
        return .object(config)
    }
}

nonisolated struct PinnedFrame: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var hex: String
    var checksum: ChecksumSettings
}

nonisolated struct FuzzSettings: Codable, Equatable, Sendable {
    enum Mode: String, Codable, CaseIterable, Identifiable {
        case list, sweep, bits
        var id: Self { self }
        var label: String {
            switch self {
            case .list: "Liste"
            case .sweep: "Balayage"
            case .bits: "Bit à bit"
            }
        }
    }
    /// Une trame par ligne, envoyées avant les essais.
    var initFrames = ""
    var initDelayMs = 500.0
    var indices: Set<Int> = []
    var mode = Mode.sweep
    var values = "00 01 7f 80 ff"
    var from: UInt8 = 0x00
    var to: UInt8 = 0xff
    var delayMs = 400.0

    func json(base: String, checksum: ChecksumSettings) throws -> JSONValue {
        let frames = initFrames.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.allSatisfy(\.isWhitespace) }
        let mode: JSONValue
        switch self.mode {
        case .list:
            guard let bytes = [UInt8](hex: values) else { throw BLEBridge.Failure(message: "Liste de valeurs invalide : « \(values) »") }
            mode = ["kind": "list", "values": .array(bytes.map { .number(Double($0)) })]
        case .sweep: mode = ["kind": "sweep", "from": .number(Double(from)), "to": .number(Double(to))]
        case .bits: mode = ["kind": "bits"]
        }
        return [
            "init": .array(frames.map { ["hex": .string($0), "delayMs": .number(initDelayMs)] }),
            "base": .string(base),
            "indices": .array(indices.sorted().map { .number(Double($0)) }),
            "mode": mode, "delayMs": .number(delayMs), "checksum": checksum.json,
        ]
    }
}

nonisolated struct Reaction: Codable, Equatable, Identifiable, Sendable {
    struct Sent: Codable, Equatable, Sendable {
        var date: Date
        var step: Int
        var index: Int?
        var value: Int?
        var frame: String
    }
    var id = UUID()
    var date = Date.now
    /// Dernières trames parties, la plus récente en premier : on réagit toujours avec un temps de retard.
    var recent: [Sent]
    var note: String
}

/// État du Laboratoire : appareil étudié, trame en cours, bibliothèque et fuzzer.
@Observable
final class LabModel {
    enum Phase: Equatable { case idle, running, paused }

    struct Report: Encodable {
        var kind = "fuzz"
        var device: String?
        var driverID: String?
        var advertisement: Discovery?
        var services: [GATTCharacteristic]
        var characteristic: String?
        var base: String
        var checksum: ChecksumSettings
        var fuzz: FuzzSettings
        var stepsSent: Int
        var stepsPlanned: Int
        var drivers: [String: String]
        var reactions: [Reaction]
        var log: [LogStore.Entry]
    }

    private(set) var target: UUID?
    /// Canal choisi à la main ; nil = celui du pilote.
    var characteristic: String?
    var hex = "7e 00 05 03 ff 00 00 00 ef"
    var checksum = ChecksumSettings()
    private(set) var pinned: [PinnedFrame]

    var fuzz = FuzzSettings()
    private(set) var phase = Phase.idle
    private(set) var plan: [FuzzStep] = []
    private(set) var recent: [Reaction.Sent] = []
    private(set) var stepsSent = 0
    var reactions: [Reaction] = []
    var message: String?

    @ObservationIgnored private let devices: DeviceController
    @ObservationIgnored private let lighting: LightingController
    @ObservationIgnored private let log: LogStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var run: Task<Void, Never>?
    private var bridge: BLEBridge { devices.bridge }

    init(devices: DeviceController, lighting: LightingController, log: LogStore, defaults: UserDefaults = .standard) {
        self.devices = devices
        self.lighting = lighting
        self.log = log
        self.defaults = defaults
        pinned = defaults.data(forKey: "pinned").flatMap { try? JSONDecoder().decode([PinnedFrame].self, from: $0) } ?? []
    }

    // MARK: Appareil

    var services: [GATTCharacteristic] { target.flatMap { bridge.services[$0] } ?? [] }
    var link: BLEBridge.Link { target.flatMap { bridge.links[$0] } ?? .disconnected }
    var targetName: String? {
        target.map { devices.device($0)?.name ?? bridge.discoveries[$0]?.name ?? "Appareil sans nom" }
    }
    private var driver: DriverInfo? { target.flatMap { devices.device($0) }.flatMap { devices.driver($0.driverID) } }
    var writeChannel: String? { characteristic ?? driver?.gatt.write }

    func open(_ id: UUID) {
        guard phase == .idle, id != target else { return }
        close()
        target = id
        if devices.device(id) == nil { bridge.explore(id) }
    }

    /// Un appareil enregistré reste connecté : le tableau de bord s'en sert.
    func close() {
        guard phase == .idle else { return }
        if let target, bridge.isExploring(target) { bridge.disconnect(target) }
        target = nil
        characteristic = nil
        recent = []
        reactions = []
        stepsSent = 0
        plan = []
    }

    // MARK: Trame

    func sealed() async throws -> [UInt8] {
        guard let bytes = [UInt8](hex: hex) else { throw BLEBridge.Failure(message: "Trame hexadécimale invalide") }
        if checksum.kind == .none { return bytes }
        return try await devices.engine.lab("applyChecksum", [.array(bytes.map { .number(Double($0)) }), checksum.json])
    }

    func send() async {
        do {
            try await transmit(try await sealed())
            message = nil
        } catch { message = error.localizedDescription }
    }

    private func transmit(_ bytes: [UInt8]) async throws {
        guard let target else { throw BLEBridge.Failure(message: "Choisissez d'abord un appareil") }
        var write = CoreWrite(bytes: bytes, verified: false)
        if let characteristic {
            write.characteristic = characteristic
            write.withResponse = services.first { $0.uuid == characteristic }?.properties.contains("write") ?? false
        }
        try await bridge.write(write, to: target)
    }

    func pin(named name: String) {
        pinned.append(PinnedFrame(name: name, hex: hex, checksum: checksum))
        savePinned()
    }
    func unpin(_ id: UUID) {
        pinned.removeAll { $0.id == id }
        savePinned()
    }
    func load(_ frame: PinnedFrame) {
        guard phase == .idle else { return }
        hex = frame.hex
        checksum = frame.checksum
        fuzz.indices = []
    }
    private func savePinned() {
        if let data = try? JSONEncoder().encode(pinned) { defaults.set(data, forKey: "pinned") }
    }

    // MARK: Fuzzer

    func start() async {
        guard phase == .idle else { return }
        guard link == .ready else { message = "Appareil non connecté"; return }
        phase = .running
        do {
            plan = try await devices.engine.lab("planFuzz", [try fuzz.json(base: hex, checksum: checksum)])
        } catch {
            phase = .idle
            message = error.localizedDescription
            return
        }
        // Arrêt demandé pendant le calcul du plan.
        guard phase == .running else { return }
        lighting.stopEffect(restore: false)
        message = nil
        stepsSent = 0
        recent = []
        run = Task { await execute(plan) }
    }

    private func execute(_ steps: [FuzzStep]) async {
        do {
            for (number, step) in steps.enumerated() {
                while phase == .paused { try await Task.sleep(for: .milliseconds(30)) }
                try Task.checkCancellation()
                try await transmit(step.bytes)
                stepsSent = number + 1
                recent.insert(.init(date: .now, step: number + 1, index: step.index, value: step.value, frame: step.bytes.hex), at: 0)
                if recent.count > 8 { recent.removeLast() }
                try await Task.sleep(for: .milliseconds(step.delayAfterMs))
            }
            message = "Terminé : \(steps.count) trames envoyées, trame de base rétablie."
        } catch is CancellationError {
            await restoreBase()
        } catch {
            // Une trame qui fait décrocher l'appareil est en soi un résultat.
            reactions.append(Reaction(recent: recent, note: "Interrompu : \(error.localizedDescription)"))
            message = "Interrompu à la trame \(stepsSent + 1) : \(error.localizedDescription)"
        }
        phase = .idle
        run = nil
    }

    func togglePause() {
        if phase != .idle { phase = phase == .paused ? .running : .paused }
    }

    /// Arrêt d'urgence : plus aucun essai ne part, puis la trame de base est renvoyée.
    func stop() {
        if let run { run.cancel() } else { phase = .idle }
    }

    func restoreBase() async {
        do {
            let base: [UInt8]
            if let planned = plan.last(where: { $0.kind == "restore" })?.bytes, phase != .idle { base = planned } else { base = try await sealed() }
            // Tâche neuve : celle du fuzzer est déjà annulée.
            try await Task { try await transmit(base) }.value
            message = "Trame de base renvoyée."
        } catch { message = "Trame de base non renvoyée : \(error.localizedDescription)" }
    }

    /// Fige les trames au moment exact du geste et met en pause, le temps d'écrire la note.
    func mark() -> Reaction.ID? {
        guard !recent.isEmpty else { return nil }
        if phase == .running { phase = .paused }
        let reaction = Reaction(recent: recent, note: "")
        reactions.append(reaction)
        return reaction.id
    }

    func report() -> Report {
        Report(
            device: targetName, driverID: driver?.id, advertisement: target.flatMap { bridge.discoveries[$0] }, services: services,
            characteristic: writeChannel, base: hex, checksum: checksum, fuzz: fuzz, stepsSent: stepsSent, stepsPlanned: plan.count,
            drivers: devices.engine.fingerprints, reactions: reactions, log: log.entries.filter { $0.device == target }
        )
    }
}
