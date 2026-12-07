import SwiftUI

/// Grille unique : groupes et appareils côte à côte.
struct DashboardView: View {
    let model: AppModel
    let showDevices: () -> Void
    @State private var path: [HomeTarget] = []
    @State private var isEditing = false
    @State private var width: CGFloat = 0
    @State private var drag: Drag?
    @ScaledMetric private var rowHeight = 76.0
    var theme = ThemeManager()
    @State private var group: LightGroup?
    @State private var managed: ManagedDevice?

    private struct ManagedDevice: Identifiable { var id: UUID }
    private struct Drag: Equatable {
        var id: UUID
        var translation = CGSize.zero
    }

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
                    if !isEditing {
                        Button("Nouveau groupe", systemImage: "plus") { group = LightGroup(name: "", icon: "lightbulb.2.fill", members: []) }
                    }
                    Button(isEditing ? "OK" : "Éditer") { withAnimation { isEditing.toggle() } }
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
                tiles
            }
            .padding()
        }
        .sensoryFeedback(.impact(weight: .light), trigger: drag?.id) { $1 != nil }
    }

    private var tiles: some View {
        let tiles = model.home.tiles, grid = TileGrid(width: width, minHeight: rowHeight), frames = grid.frames(tiles)
        let from = drag.flatMap { drag in tiles.firstIndex { $0.id == drag.id } }
        let destination = from.map { grid.destination(tiles, from: $0, translation: drag?.translation ?? .zero) }
        // Pendant un déplacement, les autres tuiles montrent déjà la disposition obtenue au lâcher.
        let preview = if let from, let destination { grid.frames(TileGrid.moved(tiles, from: from, to: destination)) } else { frames }
        return ZStack(alignment: .topLeading) {
            if let drag, let slot = preview[drag.id] {
                RoundedRectangle(cornerRadius: 24).fill(theme.accent.opacity(0.15))
                    .strokeBorder(theme.accent, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
                    .frame(width: slot.width, height: slot.height)
                    .offset(x: slot.minX, y: slot.minY)
                    .accessibilityHidden(true)
            }
            GlassEffectContainer(spacing: 6) {
                TilePlacement {
                    if width > 0 {
                        ForEach(Array(tiles.enumerated()), id: \.element.id) { index, tile in
                            let target = model.home.target(tile.id), lifted = drag?.id == tile.id
                            let frame = (lifted ? frames : preview)[tile.id] ?? .zero
                            TileView(model: model, target: target, tile: tile, isEditing: isEditing) {
                                if isEditing { edit(target) } else { path.append(target) }
                            } move: { translation, phase in
                                move(tile.id, translation, phase)
                            }
                            .frame(width: frame.width, height: frame.height)
                            .contentShape(.rect(cornerRadius: 24))
                            .accessibilityActions {
                                if isEditing {
                                    if index > 0 { Button("Déplacer avant") { model.home.move(tile.id, to: index - 1) } }
                                    if index < tiles.count - 1 { Button("Déplacer après") { model.home.move(tile.id, to: index + 1) } }
                                }
                            }
                            .opacity(lifted ? 0 : 1)
                            .offset(lifted ? drag?.translation ?? .zero : .zero)
                            // Les voisines s'écartent en douceur, la tuile tenue colle au doigt.
                            .transaction { if lifted { $0.animation = nil } }
                            // En dernier : placé avant les effets ci-dessus, le menu ne s'ouvre pas.
                            .contentShape(.contextMenuPreview, .rect(cornerRadius: 24))
                            .contextMenu { if !isEditing { menu(target) } }
                            .layoutValue(key: TilePlacement.Frame.self, value: frame)
                            .zIndex(lifted ? 1 : 0)
                        }
                    }
                }
            }
            // Le conteneur fond ses verres sur un seul plan : la tuile tenue est redessinée au-dessus.
            if let drag, let from, let frame = frames[drag.id] {
                TileView(model: model, target: model.home.target(drag.id), tile: tiles[from], isEditing: true) {} move: { _, _ in }
                    .frame(width: frame.width, height: frame.height)
                    .scaleEffect(1.04)
                    .offset(x: frame.minX + drag.translation.width, y: frame.minY + drag.translation.height)
                    .transaction { $0.animation = nil }
                    .transition(.identity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: max(frames.values.map(\.maxY).max() ?? 0, preview.values.map(\.maxY).max() ?? 0), alignment: .topLeading)
        .animation(.spring, value: destination)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .sensoryFeedback(.selection, trigger: destination) { $0 != nil && $1 != nil }
    }

    private func move(_ id: UUID, _ translation: CGSize, _ phase: HoldAndDrag.Phase) {
        if phase == .moving { return drag = Drag(id: id, translation: translation) }
        let tiles = model.home.tiles
        withAnimation(.spring) {
            drag = nil
            guard phase == .dropped, let from = tiles.firstIndex(where: { $0.id == id }) else { return }
            model.home.move(id, to: TileGrid(width: width, minHeight: rowHeight).destination(tiles, from: from, translation: translation))
        }
    }

    private func edit(_ target: HomeTarget) {
        switch target {
        case .group(let id): group = model.home.group(id)
        case .device(let id): managed = ManagedDevice(id: id)
        }
    }

    private static let quickColors = ["white-2000", "white-7000", "FF0000", "0000FF", "8C00FF", "00FF00"].compactMap(LEDColorEntity.init(code:))

    @ViewBuilder private func menu(_ target: HomeTarget) -> some View {
        let members = model.home.members(target), ids = Set(members.map(\.id)), links = members.map { model.bridge.links[$0.id] ?? .disconnected }
        Group {
            Menu("Couleurs rapides", systemImage: "paintpalette") {
                buttons(Self.quickColors, ids)
                let favorites = model.lighting.favorites.compactMap { LEDColorEntity(code: $0.hex) }
                if !favorites.isEmpty { Section("Favoris") { buttons(favorites, ids) } }
            }
            Section("Luminosité") {
                ControlGroup {
                    ForEach([(100, "sun.max.fill"), (50, "sun.min.fill"), (20, "moon.fill")], id: \.0) { level, symbol in
                        Button("\(level) %", systemImage: symbol) { model.lighting.quick(["type": "brightness", "value": .number(Double(level))], on: ids) }
                    }
                }
            }
        }
        .disabled(!links.contains(.ready))
        Section {
            if links.contains(where: { $0 != .ready && $0 != .connecting }) {
                Button(members.count > 1 ? "Tout connecter" : "Connecter", systemImage: "link") { members.forEach(model.devices.connect) }
            }
            if members.contains(where: { model.bridge.isOpen($0.id) }) {
                Button(members.count > 1 ? "Tout déconnecter" : "Déconnecter", systemImage: "personalhotspot.slash") {
                    model.lighting.leaveEffect(members.map(\.id))
                    members.forEach { model.devices.disconnect($0.id) }
                }
            }
        }
        Section {
            Button("Ouvrir les réglages", systemImage: "slider.horizontal.3") { path.append(target) }
            Button("Modifier la grille", systemImage: "square.grid.2x2") { withAnimation { isEditing = true } }
        }
    }

    private func buttons(_ colors: [LEDColorEntity], _ ids: Set<UUID>) -> some View {
        ForEach(colors) { color in
            Button(color.name, systemImage: "circle.fill") { model.lighting.quick(color.command, on: ids) }.tint(color.preview.color)
        }
    }
}

/// Pose chaque tuile dans son cadre, pour que l'aperçu du menu d'appui long soit au bon endroit.
private struct TilePlacement: Layout {
    struct Frame: LayoutValueKey { static let defaultValue = CGRect.zero }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.reduce(CGSize.zero) { CGSize(width: max($0.width, $1[Frame.self].maxX), height: max($0.height, $1[Frame.self].maxY)) }
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            let frame = subview[Frame.self]
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: .init(frame.size))
        }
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
