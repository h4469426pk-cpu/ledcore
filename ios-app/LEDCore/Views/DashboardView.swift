import SwiftUI
import UniformTypeIdentifiers

/// Grille unique : groupes et appareils côte à côte.
struct DashboardView: View {
    let model: AppModel
    let showDevices: () -> Void
    @State private var path: [HomeTarget] = []
    @State private var editing = false
    @State private var dragged: UUID?
    @State private var hovered: UUID?
    var theme = ThemeManager()
    @State private var group: LightGroup?
    @State private var managed: ManagedDevice?

    private struct ManagedDevice: Identifiable { var id: UUID }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if model.devices.devices.isEmpty {
                    ContentUnavailableView {
                        Label("Aucun appareil", systemImage: "lightbulb.led")
                    } description: {
                        Text("Appairez votre barre ou vos rubans pour les piloter.")
                    } actions: {
                        Button("Appairer un appareil", action: showDevices).prominent()
                    }
                } else {
                    grid
                }
            }
            .background { ThemeBackground() }
            .navigationTitle("Pilotage")
            .navigationDestination(for: HomeTarget.self) { DeviceDetailView(model: model, target: $0) }
            .toolbar {
                if !model.devices.devices.isEmpty {
                    if !editing {
                        Button("Nouveau groupe", systemImage: "plus") { group = LightGroup(name: "", icon: "lightbulb.2.fill", members: []) }
                    }
                    Button(editing ? "Terminer" : "Modifier", systemImage: editing ? "checkmark" : "square.grid.2x2") { withAnimation { editing.toggle() } }
                }
            }
            // Retour à la grille : les réglages portent de nouveau sur tous les appareils.
            .onAppear { model.lighting.setFocus(nil) }
        }
        .sheet(item: $group) { GroupEditor(model: model, group: $0) }
        .sheet(item: $managed) { device in
            NavigationStack { DeviceSettingsView(model: model, id: device.id).toolbar { Button("OK", systemImage: "checkmark") { managed = nil } } }
        }
    }

    private var grid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                BluetoothNotice(availability: model.bridge.availability)
                if let problem = model.lighting.problem { Label(problem, systemImage: "exclamationmark.triangle").font(.footnote).card() }
                if editing { Text("Maintenez une tuile puis glissez-la pour la déplacer.").font(.footnote).foregroundStyle(.secondary) }
                GlassEffectContainer(spacing: 6) {
                    TileGrid(spacing: 12) {
                        ForEach(model.home.tiles) { tile in
                            let target = model.home.target(tile.id)
                            TileView(model: model, target: target, isWide: tile.isWide, editing: editing) {
                                if editing { edit(target) } else { path.append(target) }
                            }
                            .contextMenu { menu(tile, target) }
                            .onDrag {
                                dragged = tile.id
                                return NSItemProvider(object: tile.id.uuidString as NSString)
                            }
                            .onDrop(of: [.text], delegate: TileDrop(target: tile.id, dragged: $dragged, hovered: $hovered, home: model.home))
                            .overlay {
                                if hovered == tile.id, dragged != tile.id { RoundedRectangle(cornerRadius: 24).strokeBorder(theme.accent, lineWidth: 3) }
                            }
                            .layoutValue(key: TileGrid.IsWide.self, value: tile.isWide)
                        }
                    }
                }
            }
            .padding()
        }
    }

    private func edit(_ target: HomeTarget) {
        switch target {
        case .group(let id): group = model.home.group(id)
        case .device(let id): managed = ManagedDevice(id: id)
        }
    }

    @ViewBuilder private func menu(_ tile: HomeLayout.Tile, _ target: HomeTarget) -> some View {
        Button(tile.isWide ? "Rétrécir" : "Étirer", systemImage: TileView.resizeIcon(tile.isWide)) { withAnimation { model.home.resize(tile.id) } }
        let tiles = model.home.tiles
        if let index = tiles.firstIndex(of: tile) {
            if index > 0 { Button("Déplacer avant", systemImage: "arrow.up") { withAnimation { model.home.move(tile.id, to: tiles[index - 1].id) } } }
            if index < tiles.count - 1 {
                Button("Déplacer après", systemImage: "arrow.down") { withAnimation { model.home.move(tile.id, to: tiles[index + 1].id) } }
            }
        }
        switch target {
        case .group(let id):
            Button("Modifier le groupe", systemImage: "slider.horizontal.3") { edit(target) }
            Button("Supprimer le groupe", systemImage: "trash", role: .destructive) { withAnimation { model.home.deleteGroup(id) } }
        case .device: Button("Gérer l'appareil", systemImage: "info.circle") { edit(target) }
        }
    }
}

/// Déplace au lâcher : réorganiser pendant le glissement ferait bouger les tuiles sous le doigt.
private struct TileDrop: DropDelegate {
    let target: UUID
    @Binding var dragged: UUID?
    @Binding var hovered: UUID?
    let home: HomeLayout

    func validateDrop(info: DropInfo) -> Bool { dragged != nil }
    func dropEntered(info: DropInfo) { hovered = target }
    func dropExited(info: DropInfo) { if hovered == target { hovered = nil } }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool {
        hovered = nil
        guard let dragged else { return false }
        withAnimation { home.move(dragged, to: target) }
        self.dragged = nil
        return true
    }
}

/// Deux colonnes sur iPhone, davantage sur un écran large. Une tuile compacte comble le trou laissé par une étendue.
struct TileGrid: Layout {
    struct IsWide: LayoutValueKey { static let defaultValue = false }
    var spacing: CGFloat

    nonisolated static func columns(_ width: CGFloat) -> Int { max(2, Int(width / 200) / 2 * 2) }

    /// Ligne et colonne de chaque tuile.
    nonisolated static func cells(_ wide: [Bool], columns: Int) -> [(row: Int, column: Int)] {
        var taken: [[Bool]] = []
        return wide.map { wide in
            let span = wide ? 2 : 1
            var row = 0
            while true {
                if row == taken.count { taken.append(Array(repeating: false, count: columns)) }
                if let column = stride(from: 0, through: columns - span, by: span).first(where: { start in (start..<start + span).allSatisfy { !taken[row][$0] } }) {
                    for index in column..<column + span { taken[row][index] = true }
                    return (row, column)
                }
                row += 1
            }
        }
    }

    private func frames(_ width: CGFloat, _ subviews: Subviews) -> (frames: [CGRect], height: CGFloat) {
        let columns = Self.columns(width), unit = (width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
        let cells = Self.cells(subviews.map { $0[IsWide.self] }, columns: columns)
        let widths = subviews.map { $0[IsWide.self] ? unit * 2 + spacing : unit }
        var heights = Array(repeating: CGFloat.zero, count: (cells.map(\.row).max() ?? -1) + 1)
        for (index, cell) in cells.enumerated() {
            heights[cell.row] = max(heights[cell.row], subviews[index].sizeThatFits(.init(width: widths[index], height: nil)).height)
        }
        let tops = heights.reduce(into: [CGFloat.zero]) { $0.append($0.last! + $1 + spacing) }
        return (zip(cells, widths).map { cell, width in
            CGRect(x: CGFloat(cell.column) * (unit + spacing), y: tops[cell.row], width: width, height: heights[cell.row])
        }, max(0, tops.last! - spacing))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 360, height: 0)).width
        return CGSize(width: width, height: frames(width, subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(bounds.width, subviews).frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: .init(frame.size))
        }
    }
}

/// Pastille : marche/arrêt. Reste de la tuile : réglages.
struct TileView: View {
    let model: AppModel
    let target: HomeTarget
    let isWide: Bool
    let editing: Bool
    let open: () -> Void
    @State private var taps = 0
    @ScaledMetric private var compactHeight = 76.0
    @ScaledMetric private var wideHeight = 124.0
    var theme = ThemeManager()

    static func resizeIcon(_ isWide: Bool) -> String {
        isWide ? "arrow.right.and.line.vertical.and.arrow.left" : "arrow.left.and.line.vertical.and.arrow.right"
    }

    var body: some View {
        let status = TileStatus(model: model, target: target)
        Button(action: open) {
            VStack(alignment: .leading, spacing: 2) {
                Text(status.name).font(isWide ? .headline : .subheadline.weight(.semibold)).lineLimit(isWide ? 1 : 2)
                Text(status.detail).font(isWide ? .subheadline : .caption).lineLimit(1)
            }
            .minimumScaleFactor(0.8)
            .padding(.leading, isWide ? 16 : 66)
            .padding(.trailing, editing && !isWide ? 44 : 12)
            .padding(.bottom, isWide ? 14 : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isWide ? .bottomLeading : .leading)
            .frame(minHeight: isWide ? wideHeight : compactHeight)
            .contentShape(.rect(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(status.name), \(status.detail)")
        .accessibilityHint(editing ? "Modifier" : "Ouvrir les réglages")
        .overlay(alignment: isWide ? .topLeading : .leading) {
            Button {
                taps += 1
                model.lighting.send(["type": "power", "on": .bool(!status.isOn)], to: Set(status.ready.map(\.id)))
            } label: {
                Image(systemName: status.icon).font(.title3).foregroundStyle(status.iconStyle)
                    .frame(width: 44, height: 44)
                    .background(status.fill, in: .circle)
                    .overlay { Circle().strokeBorder(.primary.opacity(status.isOn ? 0.15 : 0)) }
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .disabled(status.ready.isEmpty || editing)
            .padding(isWide ? 14 : 12)
            .accessibilityLabel("\(status.isOn ? "Éteindre" : "Allumer") \(status.name)")
        }
        .overlay(alignment: isWide ? .topTrailing : .trailing) {
            if editing {
                Button { withAnimation { model.home.resize(target.id) } } label: {
                    Image(systemName: Self.resizeIcon(isWide)).frame(width: 44, height: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isWide ? "Rétrécir \(status.name)" : "Étirer \(status.name)")
            }
        }
        .foregroundStyle(status.isOn ? .black : .white)
        // Allumée : verre clair. Éteinte : verre sombre. Quelle que soit l'apparence de l'app.
        .glassEffect(theme.chrome.tint(status.isOn ? .white.opacity(theme.isDark ? 0.85 : 0.65) : .black.opacity(theme.isDark ? 0.35 : 0.6)).interactive(), in: .rect(cornerRadius: 24))
        .environment(\.colorScheme, status.isOn ? .light : .dark)
        .sensoryFeedback(.impact(weight: .medium), trigger: taps)
        .animation(.smooth(duration: 0.25), value: status.isOn)
    }
}

/// Ce qu'une tuile affiche, pour un appareil comme pour un groupe.
struct TileStatus {
    var name: String
    var icon: String
    var detail: String
    var isOn: Bool
    /// nil : couleurs décidées par l'appareil, ou rien d'allumé.
    var color: RGBColor?
    var ready: [SavedDevice]

    init(model: AppModel, target: HomeTarget) {
        let members = model.home.members(target), bridge = model.bridge
        ready = members.filter { bridge.links[$0.id] == .ready }
        let states = ready.map { LightState($0.state) }, lit = zip(ready, states).filter { $0.1.isOn }
        isOn = !lit.isEmpty
        color = lit.lazy.compactMap { $0.1.displayed }.first
        switch target {
        case .device:
            name = members.first?.name ?? "Appareil"
            icon = members.first.map(model.devices.icon) ?? "lightbulb.led.fill"
        case .group(let id):
            let group = model.home.group(id)
            name = group?.name ?? "Groupe"
            icon = group?.icon ?? "lightbulb.2.fill"
        }
        let modes = Set(lit.map { Self.mode($0.0, $0.1, model) })
        if members.isEmpty { detail = "Aucun appareil" }
        else if ready.isEmpty { detail = members.count == 1 ? (bridge.links[members[0].id] ?? .disconnected).label : "Hors connexion" }
        else if lit.isEmpty { detail = "Éteint" }
        else if lit.count < members.count { detail = "\(lit.count) sur \(members.count) allumé\(lit.count > 1 ? "s" : "")" }
        else { detail = modes.count == 1 ? modes.first! : "\(lit.count) allumés" }
    }

    /// Effet en cours, sinon luminosité.
    static func mode(_ device: SavedDevice, _ state: LightState, _ model: AppModel) -> String {
        if let running = model.lighting.running, running.devices.contains(device.id) { return running.effect.name }
        return switch state.look {
        case .effect(let id, _): model.devices.driver(device.driverID)?.effects.first { $0.id == id }?.name ?? "Effet n° \(id)"
        case .candle: "Bougie"
        case .color, .white: "\(Int(state.brightness)) %"
        }
    }

    var fill: AnyShapeStyle {
        guard isOn else { return AnyShapeStyle(.white.opacity(0.12)) }
        if let color { return AnyShapeStyle(color.color) }
        return AnyShapeStyle(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center))
    }
    var iconStyle: AnyShapeStyle {
        guard isOn else { return AnyShapeStyle(.white.opacity(0.6)) }
        return AnyShapeStyle((color?.luminance ?? 0) > 0.18 ? Color.black : .white)
    }
}

/// Création et modification d'un groupe.
struct GroupEditor: View {
    let model: AppModel
    @State var group: LightGroup
    @Environment(\.dismiss) private var dismiss

    private var name: String { group.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section("Nom") { TextField("Salon, bureau…", text: $group.name) }
                    Section("Appareils") {
                        Toggle("Tous, y compris les prochains", isOn: Binding { group.members == nil } set: { group.members = $0 ? nil : model.devices.devices.map(\.id) })
                        if group.members != nil {
                            ForEach(model.devices.devices) { device in
                                Toggle(isOn: Binding { group.members?.contains(device.id) == true } set: { included in
                                    group.members?.removeAll { $0 == device.id }
                                    if included { group.members?.append(device.id) }
                                }) { Label(device.name, systemImage: model.devices.icon(device)) }
                            }
                        }
                    }
                    Section("Icône") { IconPicker(selection: $group.icon) }
                    if model.home.group(group.id) != nil {
                        Button("Supprimer le groupe", systemImage: "trash", role: .destructive) {
                            model.home.deleteGroup(group.id)
                            dismiss()
                        }
                    }
                }
                .themedRows()
            }
            .themedBackground()
            .navigationTitle(model.home.group(group.id) == nil ? "Nouveau groupe" : "Modifier le groupe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer", systemImage: "checkmark") {
                        group.name = name
                        model.home.save(group)
                        dismiss()
                    }
                    .disabled(name.isEmpty || group.members?.isEmpty == true)
                }
            }
        }
    }
}
