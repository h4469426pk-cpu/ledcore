import SwiftUI

struct ConsoleView: View {
    private struct Export: Encodable {
        struct Device: Encodable {
            var id: UUID
            var name: String
            var driverID: String
            var link: String
            var metrics: BLEBridge.Metrics
        }
        var coreSHA256: String
        var devices: [Device]
        var entries: [LogStore.Entry]
    }

    let model: AppModel
    @State private var shown: [LogStore.Entry] = []
    @State private var paused = false
    @State private var kinds = Set(LogStore.Kind.allCases)
    @State private var device: UUID?
    @State private var search = ""
    @State private var message: String?
    @State private var exporting = false

    private struct Filter: Equatable {
        var kinds: Set<LogStore.Kind>
        var device: UUID?
        var search: String
        var paused: Bool
    }

    var body: some View {
        NavigationStack {
            List {
                Group {
                    if !model.devices.devices.isEmpty { Section("Santé Bluetooth") { ForEach(model.devices.devices) { metrics($0) } } }
                    Section {
                        KindFilter(kinds: $kinds)
                        Picker("Appareil", selection: $device) {
                            Text("Tous").tag(UUID?.none)
                            ForEach(model.devices.devices) { Text($0.name).tag(UUID?.some($0.id)) }
                        }
                        if let message { Text(message).font(.footnote) }
                    }
                    Section(paused ? "Trames (en pause)" : "Trames") {
                        if shown.isEmpty { Text("Aucune trame ne correspond aux filtres.").foregroundStyle(.secondary) }
                        ForEach(shown) { LogRow(entry: $0, device: name($0.device)) }
                    }
                }
                .themedRows()
            }
            .themedBackground()
            .navigationTitle("Console")
            .searchable(text: $search, prompt: "Octets ou texte")
            .toolbar {
                Button(paused ? "Reprendre" : "Pause", systemImage: paused ? "play.fill" : "pause.fill") { paused.toggle() }
                Menu("Journal", systemImage: "ellipsis") {
                    Button("Envoyer au Mac", systemImage: "square.and.arrow.up") { Task { await export() } }.disabled(exporting)
                    Button("Effacer", systemImage: "trash", role: .destructive) {
                        model.log.clear()
                        shown = []
                    }
                }
            }
            // Un effet produit des dizaines de trames par seconde : la liste suit quatre fois par seconde.
            .task(id: Filter(kinds: kinds, device: device, search: search, paused: paused)) {
                repeat {
                    refresh()
                    try? await Task.sleep(for: .milliseconds(250))
                } while !Task.isCancelled && !paused
            }
            .task {
                while !Task.isCancelled {
                    model.bridge.refreshRSSI()
                    try? await Task.sleep(for: .seconds(3))
                }
            }
        }
    }

    private func refresh() {
        // En pause, un changement de filtre s'applique encore aux trames déjà figées.
        let limit = paused ? shown.first?.id ?? .max : .max
        let next = Array(model.log.entries.reversed().lazy.filter { entry in
            entry.id <= limit && kinds.contains(entry.kind) && (device == nil || entry.device == device)
                && (search.isEmpty || entry.text.localizedCaseInsensitiveContains(search))
        }.prefix(500))
        if next.map(\.id) != shown.map(\.id) { shown = next }
    }

    private func name(_ id: UUID?) -> String? {
        id.map { model.devices.device($0)?.name ?? model.bridge.discoveries[$0]?.name ?? "Appareil" }
    }

    private func metrics(_ device: SavedDevice) -> some View {
        let metrics = model.bridge.metrics[device.id] ?? .init()
        let link = model.bridge.links[device.id] ?? .disconnected
        let signal = metrics.rssi.map { "\($0) dBm" } ?? "–", latency = metrics.latencyMs.map { "\(Int($0.rounded())) ms" } ?? "–"
        return DisclosureGroup {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 80), alignment: .leading)], alignment: .leading, spacing: 8) {
                Metric(title: "Signal", value: signal)
                Metric(title: "Latence", value: latency)
                Metric(title: "TX", value: "\(metrics.sent)")
                Metric(title: "RX", value: "\(metrics.received)")
                Metric(title: "Erreurs", value: "\(metrics.errors)")
                Metric(title: "Coupures", value: "\(metrics.reconnections)")
            }
        } label: {
            LabeledContent(device.name) { Text(link == .ready ? "\(signal) · \(latency)" : link.label).font(.subheadline).monospacedDigit() }
        }
    }

    private func export() async {
        exporting = true
        defer { exporting = false }
        let report = Export(
            coreSHA256: model.engine.activeSHA256,
            devices: model.devices.devices.map {
                .init(id: $0.id, name: $0.name, driverID: $0.driverID, link: (model.bridge.links[$0.id] ?? .disconnected).label,
                      metrics: model.bridge.metrics[$0.id] ?? .init())
            },
            entries: model.log.entries
        )
        do { message = "Enregistré sur le Mac : data/\(try await model.server.upload(report, to: "/api/logs/upload"))" }
        catch { message = "Envoi impossible : \(error.localizedDescription)" }
    }
}

private struct Metric: View {
    let title: String
    let value: String
    var body: some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.subheadline).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

private struct KindFilter: View {
    @Binding var kinds: Set<LogStore.Kind>

    var body: some View {
        HStack {
            ForEach(LogStore.Kind.allCases, id: \.self) { kind in
                EffectButton(name: kind.rawValue, selected: kinds.contains(kind)) { kinds.formSymmetricDifference([kind]) }
            }
        }
    }
}

struct LogRow: View {
    let entry: LogStore.Entry
    let device: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(entry.kind.rawValue).fontWeight(.bold).foregroundStyle(entry.kind.color)
                Text(entry.date, format: .dateTime.hour().minute().second().secondFraction(.fractional(3))).monospacedDigit()
                Text([device, entry.characteristic].compactMap(\.self).joined(separator: " · ")).lineLimit(1)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            Text(entry.text).font(.footnote.monospaced()).textSelection(.enabled)
        }
    }
}

extension LogStore.Kind {
    var color: Color {
        switch self {
        case .tx: .blue
        case .rx: .green
        case .error: .red
        case .info: .secondary
        }
    }
}
