import Foundation
import Observation

/// Trame gardée dans la bibliothèque du Laboratoire.
nonisolated struct PinnedFrame: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var tokens: [FrameToken]
}

nonisolated extension PinnedFrame {
    private enum Legacy: String, CodingKey { case hex, checksum }

    /// Avant le constructeur, une trame épinglée était un texte hexadécimal et un checksum à part.
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        if let tokens = try c.decodeIfPresent([FrameToken].self, forKey: .tokens) { self.tokens = tokens; return }
        let old = try decoder.container(keyedBy: Legacy.self)
        let checksum = try old.decode(ChecksumSettings.self, forKey: .checksum)
        let bytes = [UInt8](hex: try old.decode(String.self, forKey: .hex)) ?? []
        // Sans position, le checksum s'ajoutait à la fin.
        tokens = [FrameToken](checksum.kind != .none && checksum.at == nil ? bytes + [0] : bytes, checksum: checksum)
    }
}

/// Valeurs essayées sur un octet.
nonisolated struct FuzzValues: Codable, Equatable, Sendable {
    enum Mode: String, Codable, CaseIterable, Identifiable {
        case list, sweep, bits
        var id: Self { self }
        var label: String {
            switch self {
            case .list: "Plages"
            case .sweep: "Balayage"
            case .bits: "Bit à bit"
            }
        }
    }
    var mode = Mode.sweep
    /// Valeurs et plages : « 00 10-1f a0 ».
    var values = "00-0f 7f 80 f0-ff"
    var from: UInt8 = 0x00
    var to: UInt8 = 0xff

    /// nil si le texte est illisible.
    var ranges: [ClosedRange<UInt8>]? {
        var ranges: [ClosedRange<UInt8>] = []
        for word in values.split(whereSeparator: { $0.isWhitespace || $0 == "," }) {
            let ends = word.split(separator: "-", omittingEmptySubsequences: false).map { [UInt8](hex: String($0)) }
            switch ends.count {
            case 1: guard let bytes = ends[0] else { return nil }
                ranges += bytes.map { $0...$0 }
            case 2: guard let from = ends[0], let to = ends[1], from.count == 1, to.count == 1, from[0] <= to[0] else { return nil }
                ranges.append(from[0]...to[0])
            default: return nil
            }
        }
        return ranges.isEmpty ? nil : ranges
    }

    var count: Int {
        switch mode {
        case .list: Set((ranges ?? []).flatMap { Array($0) }).count
        case .sweep: max(0, Int(to) - Int(from) + 1)
        case .bits: 8
        }
    }

    func json() throws -> JSONValue {
        switch mode {
        case .list:
            guard let ranges else { throw BLEBridge.Failure(message: "Plages invalides : « \(values) ». Exemple : 00 10-1f a0") }
            return ["kind": "list", "values": .array(ranges.map { [.number(Double($0.lowerBound)), .number(Double($0.upperBound))] })]
        case .sweep: return ["kind": "sweep", "from": .number(Double(from)), "to": .number(Double(to))]
        case .bits: return ["kind": "bits"]
        }
    }
}

nonisolated struct FuzzSettings: Codable, Equatable, Sendable {
    /// Une trame par ligne, envoyées avant les essais.
    var initFrames = ""
    var initDelayMs = 500.0
    var indices: Set<Int> = []
    var first = FuzzValues()
    /// Deux octets à la fois : toutes les combinaisons, `second` donnant les valeurs du plus à droite.
    var isPaired = false
    var second = FuzzValues(mode: .list, values: "00-0f")
    var delayMs = 400.0

    var isComplete: Bool { isPaired ? indices.count == 2 : !indices.isEmpty }
    var frameCount: Int { isPaired ? first.count * second.count + 1 : indices.count * (first.count + 1) }

    func json(base: String, checksum: ChecksumSettings) throws -> JSONValue {
        let frames = initFrames.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.allSatisfy(\.isWhitespace) }
        let config: JSONValue = [
            "init": .array(frames.map { ["hex": .string($0), "delayMs": .number(initDelayMs)] }),
            "base": .string(base),
            "indices": .array(indices.sorted().map { .number(Double($0)) }),
            "mode": try first.json(), "delayMs": .number(delayMs), "checksum": checksum.json,
        ]
        return isPaired ? config.setting("second", try second.json()) : config
    }
}

nonisolated struct Reaction: Codable, Equatable, Identifiable, Sendable {
    enum Category: String, Codable, CaseIterable, Identifiable {
        case on, off, color, brightness, effect, clock
        var id: Self { self }
        var label: String {
            switch self {
            case .on: "ON"
            case .off: "OFF"
            case .color: "Couleur"
            case .brightness: "Luminosité"
            case .effect: "Effet"
            case .clock: "Horloge"
            }
        }
        /// Une trame d'horloge demande du code : aucune formule ne la remplace.
        var function: DriverFunction? {
            switch self {
            case .on: .powerOn
            case .off: .powerOff
            case .color: .color
            case .brightness: .brightness
            case .effect: .effect
            case .clock: nil
            }
        }
    }
    struct Sent: Codable, Equatable, Sendable {
        var date: Date
        var step: Int
        var index: Int?
        var value: Int?
        var index2: Int?
        var value2: Int?
        var frame: String
    }
    var id = UUID()
    var date = Date.now
    /// Dernières trames parties, la plus récente en premier : on réagit toujours avec un temps de retard.
    var recent: [Sent]
    var note: String
    var category: Category?
    /// Étape de la trame responsable ; nil = la plus récente.
    var chosen: Int?
    /// Celui des essais, pour savoir quel octet recalculer.
    var checksum = ChecksumSettings()

    var frame: Sent? { recent.first { $0.step == chosen } ?? recent.first }

    /// La trame, où l'octet essayé devient une variable quand la catégorie dit laquelle.
    var tokens: [FrameToken] {
        guard let frame, let bytes = [UInt8](hex: frame.frame) else { return [] }
        // Trame d'initialisation ou de base : à renvoyer telle quelle.
        guard let index = frame.index2 ?? frame.index, let value = frame.value2 ?? frame.value else { return bytes.map(FrameToken.byte) }
        var tokens = [FrameToken](bytes, checksum: checksum)
        guard tokens.indices.contains(index) else { return tokens }
        if category == .effect { tokens[index] = .variable(.effect) }
        if category == .brightness { tokens[index] = .variable(value > 100 ? .brightness255 : .brightness) }
        return tokens
    }
}

/// Réactions et réglages d'une série d'essais, gardés d'un lancement à l'autre.
nonisolated struct FuzzSession: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var date = Date.now
    var hex: String
    var checksum: ChecksumSettings
    var fuzz: FuzzSettings
    var reactions: [Reaction]
}

/// Trame en route vers un pilote.
nonisolated struct ExportItem: Equatable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var tokens: [FrameToken]
    /// nil : laissée de côté.
    var function: DriverFunction?
    /// Pour `setEffect` : ajouté à la liste des effets si le nom est rempli.
    var effect = DriverInfo.Effect(id: 0, name: "")

    var problem: String? { function.flatMap { $0.missing(in: tokens) } }

    init(_ name: String, _ tokens: [FrameToken], function: DriverFunction? = nil, effect: Int = 0) {
        self.name = name
        self.tokens = tokens
        self.function = function ?? (
            tokens.uses(.r) && tokens.uses(.g) && tokens.uses(.b) ? .color : tokens.uses(.effect) ? .effect : tokens.uses(.brightness, .brightness255) ? .brightness : nil
        )
        self.effect.id = effect
    }

    init(_ reaction: Reaction) {
        self.init(reaction.note.isEmpty ? reaction.category?.label ?? "Réaction" : reaction.note, reaction.tokens, function: reaction.category?.function)
        if reaction.category == .effect, let frame = reaction.frame, let value = frame.value2 ?? frame.value {
            effect = .init(id: value, name: reaction.note.isEmpty ? "Effet \(value)" : reaction.note)
        }
    }
}

nonisolated extension DriverFormulas {
    /// Remplace les fonctions visées, garde les autres.
    mutating func merge(_ items: [ExportItem]) throws {
        let items = items.filter { $0.function != nil }
        guard !items.isEmpty else { throw DriverFile.Invalid(reason: "Choisissez la fonction d'au moins une trame.") }
        for item in items { if let problem = item.problem { throw DriverFile.Invalid(reason: "\(item.name) : \(problem)") } }
        for function in DriverFunction.allCases {
            let candidates = Set(items.filter { $0.function == function }.map(\.tokens))
            guard let tokens = candidates.first else { continue }
            // Plusieurs effets partagent une formule ; deux formules pour une fonction seraient une erreur.
            if candidates.count > 1 { throw DriverFile.Invalid(reason: "Deux trames différentes pour \(function.label) : n'en gardez qu'une.") }
            self[function] = tokens
        }
        for item in items where item.function == .effect {
            let name = item.effect.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty { effects = (effects ?? []).filter { $0.id != item.effect.id } + [.init(id: item.effect.id, name: name)] }
        }
    }
}

/// État du Laboratoire : appareil étudié, capture, trame en construction, fuzzer et export vers un pilote.
@Observable
final class LabModel {
    enum Page: String, CaseIterable, Identifiable {
        case explore = "Explorer", build = "Construire", fuzz = "Fuzzer", export = "Exporter"
        var id: Self { self }
    }
    enum Phase: Equatable { case idle, running, paused }

    /// Bloc avec une identité : deux octets identiques restent distincts à l'écran.
    struct Block: Identifiable, Equatable {
        let id = UUID()
        var token: FrameToken
    }
    /// Curseurs du constructeur.
    struct TestValues: Equatable {
        var r = 255.0, g = 0.0, b = 0.0, brightness = 100.0, speed = 50.0, effect = 1.0
    }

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

    var page = Page.explore
    private(set) var target: UUID?
    /// Canal choisi à la main ; nil = celui du pilote.
    var characteristic: String?
    var message: String?

    /// Trames choisies dans la capture, 3 au plus.
    private(set) var compared: [LogStore.Entry] = []

    var blocks = [0x7e, 0x00, 0x05, 0x03].map { Block(token: .byte($0)) }
        + [.r, .g, .b].map { Block(token: .variable($0)) } + [0x00, 0xef].map { Block(token: .byte($0)) } { didSet { refresh() } }
    /// Seuls les curseurs envoient en direct : une trame à moitié composée ne doit pas partir.
    var values = TestValues() { didSet { if values != oldValue { refresh(sending: isLive) } } }
    var isLive = false { didSet { if isLive, !oldValue { refresh(sending: true) } } }
    private(set) var preview: [UInt8] = []
    private(set) var previewProblem: String?
    private(set) var pinned: [PinnedFrame]
    @ObservationIgnored private var sequence: UInt8 = 0
    @ObservationIgnored private var needsRefresh = false
    @ObservationIgnored private var needsSend = false
    @ObservationIgnored private var builder: Task<Void, Never>?

    /// Trame de base du fuzzer.
    var hex = "7e 00 05 03 ff 00 00 00 ef"
    var checksum = ChecksumSettings()
    var fuzz = FuzzSettings()
    private(set) var phase = Phase.idle
    private(set) var plan: [FuzzStep] = []
    private(set) var recent: [Reaction.Sent] = []
    private(set) var stepsSent = 0
    /// Enregistrées au fur et à mesure dans la session en cours.
    var reactions: [Reaction] = [] { didSet { if reactions != oldValue { saveSession() } } }
    private(set) var sessions: [FuzzSession]
    private(set) var sessionID: UUID?

    var exports: [ExportItem] = []
    /// Pilote à mettre à jour ; nil = nouveau pilote.
    var exportDriver: String?
    var exportName = ""
    var pairsTarget = true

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
        sessions = defaults.data(forKey: "fuzzSessions").flatMap { try? JSONDecoder().decode([FuzzSession].self, from: $0) } ?? []
    }

    private func store(_ value: some Encodable, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    // MARK: Appareil

    var services: [GATTCharacteristic] { target.flatMap { bridge.services[$0] } ?? [] }
    var link: BLEBridge.Link { target.flatMap { bridge.links[$0] } ?? .disconnected }
    var targetName: String? {
        target.map { devices.device($0)?.name ?? bridge.discoveries[$0]?.name ?? "Appareil sans nom" }
    }
    var driver: DriverInfo? { target.flatMap { devices.device($0) }.flatMap { devices.driver($0.driverID) } }
    var writeChannel: String? { characteristic ?? driver?.gatt.write }
    var canSend: Bool { link == .ready && writeChannel != nil }

    func open(_ id: UUID) {
        guard phase == .idle, id != target else { return }
        close()
        target = id
        exportDriver = driver?.id
        if devices.device(id) == nil { bridge.explore(id) }
    }

    /// Un appareil enregistré reste connecté : le tableau de bord s'en sert.
    func close() {
        guard phase == .idle else { return }
        if let target, bridge.isExploring(target) { bridge.disconnect(target) }
        target = nil
        characteristic = nil
        compared = []
        isLive = false
        message = nil
        exportDriver = nil
        newSession()
    }

    /// Écoute tous les canaux qui notifient.
    func listenToAll() {
        guard let target else { return }
        for channel in services where channel.canNotify && bridge.subscriptions[target]?.contains(channel.uuid) != true {
            bridge.subscribe(target, characteristic: channel.uuid, enabled: true)
        }
    }

    func compare(_ entry: LogStore.Entry) {
        if compared.contains(where: { $0.id == entry.id }) { compared.removeAll { $0.id == entry.id }; return }
        if compared.count == 3 { compared.removeFirst() }
        compared.append(entry)
    }
    func clearComparison() { compared = [] }
    var changes: Set<Int> { FrameDiff.changes(compared.compactMap { [UInt8](hex: $0.text) }) }

    // MARK: Constructeur

    var tokens: [FrameToken] {
        get { blocks.map(\.token) }
        set { blocks = newValue.map { Block(token: $0) } }
    }

    /// Ouvre une trame dans le constructeur.
    func edit(_ tokens: [FrameToken]) {
        guard phase == .idle else { return }
        self.tokens = tokens
        message = nil
        page = .build
    }

    func frame() async throws -> [UInt8] {
        try await devices.engine.lab("buildFrame", [.array(tokens.map(\.json)), [
            "r": .number(values.r), "g": .number(values.g), "b": .number(values.b), "brightness": .number(values.brightness),
            "speed": .number(values.speed), "effect": .number(values.effect), "seq": .number(Double(sequence)),
        ]])
    }

    /// Un seul calcul à la fois : un curseur rapide ne laisse partir que sa dernière valeur.
    func refresh(sending: Bool = false) {
        needsRefresh = true
        needsSend = needsSend || sending
        guard builder == nil else { return }
        builder = Task {
            while needsRefresh {
                needsRefresh = false
                let sends = needsSend && isLive && phase == .idle
                needsSend = false
                do {
                    preview = try await frame()
                    previewProblem = nil
                } catch {
                    previewProblem = error.localizedDescription
                    continue
                }
                guard sends else { continue }
                do {
                    try await emit(preview)
                    message = nil
                    try? await Task.sleep(for: .milliseconds(40))
                } catch {
                    isLive = false
                    message = "Envoi en direct arrêté : \(error.localizedDescription)"
                }
            }
            builder = nil
        }
    }

    private func emit(_ bytes: [UInt8]) async throws {
        if let target { lighting.leaveEffect([target]) }
        try await transmit(bytes)
        if tokens.uses(.seq) { sequence &+= 1 }
    }

    func send() async {
        do {
            let bytes = try await frame()
            try await emit(bytes)
            message = "Envoyé : \(bytes.hex)"
        } catch { message = error.localizedDescription }
    }

    /// Renvoie une trame relevée, pour confirmer son effet.
    func resend(_ hex: String) async {
        guard phase != .running, let bytes = [UInt8](hex: hex) else { return }
        do {
            try await transmit(bytes)
            message = "Renvoyé : \(bytes.hex)"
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
        pinned.append(PinnedFrame(name: name, tokens: tokens))
        store(pinned, "pinned")
    }
    func unpin(_ id: UUID) {
        pinned.removeAll { $0.id == id }
        store(pinned, "pinned")
    }

    /// La trame construite, avec les valeurs des curseurs, devient la base du fuzzer.
    func fuzzBuilt() async {
        guard phase == .idle else { return }
        do {
            let bytes = try await frame()
            newSession()
            hex = bytes.hex
            checksum = ChecksumSettings()
            for (index, token) in tokens.enumerated() {
                if case .checksum(var settings) = token {
                    settings.at = index
                    checksum = settings
                }
            }
            fuzz.indices = []
            message = nil
            page = .fuzz
        } catch { message = error.localizedDescription }
    }

    // MARK: Sessions

    /// Une réaction marquée ne se perd pas : la session est créée à la première, puis tenue à jour.
    private func saveSession() {
        guard !reactions.isEmpty || sessionID != nil else { return }
        let known = sessions.first { $0.id == sessionID }
        let session = FuzzSession(
            id: known?.id ?? UUID(), name: known?.name ?? targetName ?? "Session", date: known?.date ?? .now,
            hex: hex, checksum: checksum, fuzz: fuzz, reactions: reactions
        )
        sessionID = reactions.isEmpty ? nil : session.id
        if let index = sessions.firstIndex(where: { $0.id == session.id }) { sessions[index] = session } else { sessions.insert(session, at: 0) }
        if reactions.isEmpty { sessions.removeAll { $0.id == session.id } }
        store(sessions, "fuzzSessions")
    }

    func newSession() {
        guard phase == .idle else { return }
        sessionID = nil
        // Déjà enregistrées : vider l'écran ne doit pas vider la session.
        reactions = []
        recent = []
        stepsSent = 0
        plan = []
    }

    func load(_ session: FuzzSession) {
        guard phase == .idle else { return }
        newSession()
        hex = session.hex
        checksum = session.checksum
        fuzz = session.fuzz
        sessionID = session.id
        reactions = session.reactions
        message = nil
    }

    func renameSession(_ name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = sessions.firstIndex(where: { $0.id == sessionID }) else { return }
        sessions[index].name = name
        store(sessions, "fuzzSessions")
    }

    func deleteSession(_ id: UUID) {
        if id == sessionID { newSession() }
        // Session en cours d'essais : on la garde.
        guard id != sessionID else { return }
        sessions.removeAll { $0.id == id }
        store(sessions, "fuzzSessions")
    }

    // MARK: Fuzzer

    /// Trame de base, checksum compris.
    func sealed() async throws -> [UInt8] {
        guard let bytes = [UInt8](hex: hex) else { throw BLEBridge.Failure(message: "Trame hexadécimale invalide") }
        if checksum.kind == .none { return bytes }
        return try await devices.engine.lab("applyChecksum", [.array(bytes.map { .number(Double($0)) }), checksum.json])
    }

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
        if let target { lighting.leaveEffect([target]) }
        isLive = false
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
                recent.insert(.init(date: .now, step: number + 1, index: step.index, value: step.value, index2: step.index2, value2: step.value2, frame: step.bytes.hex), at: 0)
                if recent.count > 8 { recent.removeLast() }
                try await Task.sleep(for: .milliseconds(step.delayAfterMs))
            }
            message = "Terminé : \(steps.count) trames envoyées, trame de base rétablie."
        } catch is CancellationError {
            await restoreBase()
        } catch {
            // Une trame qui fait décrocher l'appareil est en soi un résultat.
            reactions.append(Reaction(recent: recent, note: "Interrompu : \(error.localizedDescription)", checksum: checksum))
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
        let reaction = Reaction(recent: recent, note: "", checksum: checksum)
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

    // MARK: Export vers un pilote

    func export(_ items: [ExportItem]) {
        exports += items
        message = nil
        page = .export
    }

    /// Réactions classées, la plus récente d'abord : si deux trames visent la même fonction, seule la plus récente est proposée.
    var sessionItems: [ExportItem] {
        var taken = DriverFormulas()
        return reactions.reversed().filter { $0.category?.function != nil }.map { reaction in
            var item = ExportItem(reaction)
            guard let function = item.function else { return item }
            if let other = taken[function], other != item.tokens { item.function = nil } else { taken[function] = item.tokens }
            return item
        }
    }

    /// Une fiche remplie avec ce que l'appareil a montré.
    func newDriver() throws -> DriverFile {
        guard let write = writeChannel else { throw DriverFile.Invalid(reason: "Choisissez un canal d'écriture dans « Explorer ».") }
        let ad = target.flatMap { bridge.discoveries[$0] }
        let hardware = ad?.name ?? target.flatMap { devices.device($0)?.hardwareName }
        let service = services.first { $0.uuid == write }?.service ?? ""
        let listened = target.flatMap { bridge.subscriptions[$0] } ?? []
        let notify = services.filter { $0.service == service && $0.canNotify }
        let name = exportName.trimmingCharacters(in: .whitespacesAndNewlines)
        return DriverFile(
            name: name.isEmpty ? targetName ?? "Nouveau pilote" : name, keywords: hardware.map { [Self.keyword($0)] } ?? [], serviceUUIDs: ad?.serviceUUIDs ?? [],
            ble: .init(service: service, write: write, notify: (notify.first { listened.contains($0.uuid) } ?? notify.first)?.uuid ?? ""),
            code: "// Les commandes viennent des trames du Laboratoire.\n"
        )
    }

    /// Partie du nom commune aux appareils du même modèle : « LEDnetWF0200330 » donne « LEDnetWF ».
    nonisolated static func keyword(_ name: String) -> String {
        let letters = name.prefix { $0.isLetter || $0 == "-" || $0 == "_" }
        return letters.count >= 3 ? String(letters) : name.trimmingCharacters(in: .whitespaces)
    }

    /// Appareil étudié pas encore enregistré : il peut être appairé avec le pilote créé.
    var pairable: Discovery? { target.flatMap { devices.device($0) == nil ? bridge.discoveries[$0] : nil } }

    func saveDriver() async throws {
        var file: DriverFile
        if let exportDriver {
            guard let known = devices.engine.library.first(where: { $0.id == exportDriver }) else { throw DriverFile.Invalid(reason: "Ce pilote n'existe plus.") }
            file = known
        } else { file = try newDriver() }
        var formulas = file.formulas ?? DriverFormulas()
        try formulas.merge(exports)
        file.formulas = formulas
        let pairing = exportDriver == nil && pairsTarget ? pairable : nil
        try await devices.engine.save(file)
        if let pairing {
            // La liaison d'exploration n'a pas de pilote : elle laisse la place.
            bridge.disconnect(pairing.id)
            devices.add(pairing, driverID: file.id)
        }
        devices.driversChanged()
        exports = []
        exportName = ""
        exportDriver = file.id
        message = "« \(file.name) » enregistré\(pairing == nil ? "." : " et appareil ajouté à Pilotage.")"
    }
}

nonisolated extension GATTCharacteristic {
    var canWrite: Bool { properties.contains("write") || properties.contains("writeWithoutResponse") }
    var canNotify: Bool { properties.contains("notify") || properties.contains("indicate") }
}
