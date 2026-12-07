import SwiftUI

/// Pastille : marche/arrêt. Reste de la tuile : réglages. En édition : déplacement et taille.
struct TileView: View {
    let model: AppModel
    let target: HomeTarget
    let tile: HomeLayout.Tile
    let isEditing: Bool
    let open: () -> Void
    let move: (CGSize, HoldAndDrag.Phase) -> Void
    @State private var taps = 0
    @State private var resizing = false
    var theme = ThemeManager()

    private var isNarrow: Bool { tile.colSpan == 1 }
    private var isTall: Bool { tile.rowSpan == 2 }

    var body: some View {
        let status = TileStatus(model: model, target: target)
        Button(action: open) {
            text(status)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isNarrow ? .bottom : isTall ? .bottomLeading : .leading)
                .contentShape(.rect(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        // En édition, un bouton se déclencherait aussi à la fin d'un déplacement.
        .allowsHitTesting(!isEditing)
        .background {
            if isEditing {
                Color.clear.contentShape(.rect).onTapGesture(perform: open)
                    .gesture(HoldAndDrag { translation, phase in
                        // Appui un peu long, sans bouger : un simple toucher.
                        let still = phase == .dropped && hypot(translation.width, translation.height) < 8
                        move(translation, still ? .cancelled : phase)
                        if still { open() }
                    })
            }
        }
        .accessibilityLabel("\(status.name), \(status.detail)")
        .accessibilityHint(isEditing ? "Modifier" : "Ouvrir les réglages")
        .overlay(alignment: isNarrow ? .top : isTall ? .topLeading : .leading) {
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
            .allowsHitTesting(!isEditing)
            .disabled(status.ready.isEmpty)
            .padding(isNarrow ? 8 : isTall ? 14 : 12)
            .accessibilityLabel("\(status.isOn ? "Éteindre" : "Allumer") \(status.name)")
            .accessibilityHidden(isEditing)
        }
        .overlay(alignment: isNarrow ? .bottom : isTall ? .topTrailing : .trailing) { if isEditing { sizeBadge(status) } }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .foregroundStyle(status.isOn ? .black : .white)
        // Allumée : verre clair. Éteinte : verre sombre. Quelle que soit l'apparence de l'app.
        // Pas de verre interactif : il avale le premier toucher dans le menu d'appui long.
        .glassEffect(theme.chrome.tint(status.isOn ? .white.opacity(theme.isDark ? 0.85 : 0.65) : .black.opacity(theme.isDark ? 0.35 : 0.6)), in: .rect(cornerRadius: 24))
        .environment(\.colorScheme, status.isOn ? .light : .dark)
        .sensoryFeedback(.impact(weight: .medium), trigger: taps)
        .animation(.smooth(duration: 0.25), value: status.isOn)
    }

    @ViewBuilder private func text(_ status: TileStatus) -> some View {
        if isNarrow {
            VStack(spacing: 2) {
                if isTall {
                    Text(status.name).font(.caption.weight(.semibold)).lineLimit(2)
                    if !isEditing { ForEach(status.lines, id: \.self) { Text($0).font(.caption2).lineLimit(1) } }
                } else if !isEditing {
                    Text(status.short).font(.caption2.weight(.medium)).lineLimit(1)
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 6)
            .padding(.bottom, isEditing ? 40 : isTall ? 12 : 9)
        } else if isTall {
            VStack(alignment: .leading, spacing: 2) {
                Text(status.name).font(.headline).lineLimit(1)
                ForEach(status.lines, id: \.self) { Text($0).font(.subheadline).lineLimit(1) }
            }
            .padding([.horizontal, .bottom], 14)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text(status.name).font(.subheadline.weight(.semibold)).lineLimit(tile.colSpan == 2 ? 2 : 1)
                Text(status.detail).font(.caption).lineLimit(1)
            }
            .padding(.leading, 66)
            .padding(.trailing, isEditing ? 52 : 12)
        }
    }

    private func sizeBadge(_ status: TileStatus) -> some View {
        Button { resizing = true } label: {
            Text(tile.size).font(.caption.weight(.bold)).monospacedDigit()
                .padding(.horizontal, 8).padding(.vertical, 4)
                .foregroundStyle(theme.onAccent)
                .background(theme.accent, in: .capsule)
                .frame(minWidth: 52, minHeight: isNarrow ? 36 : 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Taille de \(status.name), \(tile.size)")
        .popover(isPresented: $resizing) {
            SizePicker(tile: tile) { columns, rows in
                resizing = false
                withAnimation(.spring) { model.home.resize(tile.id, colSpan: columns, rowSpan: rows) }
            }
            .presentationCompactAdaptation(.popover)
        }
    }
}

/// Bref appui, puis la tuile suit le doigt. Un `DragGesture` de SwiftUI, même simultané, empêcherait la page de défiler.
struct HoldAndDrag: UIGestureRecognizerRepresentable {
    enum Phase { case moving, dropped, cancelled }
    final class Coordinator { var start = CGPoint.zero }
    let update: (CGSize, Phase) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.15
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        // Dans la fenêtre : la tuile bouge pendant le geste.
        let point = recognizer.location(in: nil)
        if recognizer.state == .began { context.coordinator.start = point }
        let start = context.coordinator.start, translation = CGSize(width: point.x - start.x, height: point.y - start.y)
        switch recognizer.state {
        case .began, .changed: update(translation, .moving)
        case .ended: update(translation, .dropped)
        default: update(.zero, .cancelled)
        }
    }
}

/// Toucher une case, ou glisser jusqu'à elle, choisit la taille dont elle est le coin.
private struct SizePicker: View {
    let tile: HomeLayout.Tile
    let choose: (Int, Int) -> Void
    @GestureState private var hovered: [Int]?
    var theme = ThemeManager()
    private let side: CGFloat = 44, gap: CGFloat = 6

    var body: some View {
        let size = hovered ?? [tile.colSpan, tile.rowSpan]
        VStack(spacing: 10) {
            Text("\(size[0])×\(size[1])").font(.headline).monospacedDigit()
            VStack(spacing: gap) {
                ForEach(1...TileGrid.rows, id: \.self) { row in
                    HStack(spacing: gap) {
                        ForEach(1...TileGrid.columns, id: \.self) { column in
                            RoundedRectangle(cornerRadius: 10)
                                .fill(column <= size[0] && row <= size[1] ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.primary.opacity(0.12)))
                                .frame(width: side, height: side)
                                .accessibilityElement()
                                .accessibilityLabel("\(column)×\(row)")
                                .accessibilityAddTraits(column == tile.colSpan && row == tile.rowSpan ? [.isButton, .isSelected] : .isButton)
                                .accessibilityAction { choose(column, row) }
                        }
                    }
                }
            }
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($hovered) { value, hovered, _ in hovered = cell(value.location) }
                    .onEnded { let size = cell($0.location); choose(size[0], size[1]) }
            )
        }
        .padding(16)
        .sensoryFeedback(.selection, trigger: size)
    }

    private func cell(_ point: CGPoint) -> [Int] {
        [(point.x, TileGrid.columns), (point.y, TileGrid.rows)].map { min(max(Int(($0 + gap / 2) / (side + gap)) + 1, 1), $1) }
    }
}

/// Ce qu'une tuile affiche, pour un appareil comme pour un groupe.
struct TileStatus {
    var name: String
    var icon: String
    var detail: String
    /// Pour une tuile 1×1.
    var short: String
    /// Pour une tuile haute : état, puis effet, couleur ou nombre d'appareils allumés.
    var lines: [String]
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

        short = ready.isEmpty ? "Hors ligne" : lit.isEmpty || modes.count == 1 ? (modes.first ?? "Éteint") : "\(lit.count)/\(members.count)"
        let levels = Set(lit.map { "\(Int($0.1.brightness)) %" }), looks = Set(lit.map { Self.look($0.0, $0.1, model) })
        lines = lit.isEmpty ? [detail] : []
        if case .group = target, !lit.isEmpty { lines = ["\(lit.count) sur \(members.count) allumé\(lit.count > 1 ? "s" : "")"] }
        // Réglages communs à tout ce qui est allumé.
        for common in [levels, looks] where common.count == 1 { lines += common }
    }

    /// Effet en cours, sinon couleur.
    static func look(_ device: SavedDevice, _ state: LightState, _ model: AppModel) -> String {
        if model.lighting.running?.devices.contains(device.id) == true { return mode(device, state, model) }
        return switch state.look {
        case .effect, .candle: mode(device, state, model)
        case .color: state.rgb.name
        case .white(let kelvin): LEDColorEntity(code: "white-\(Int(kelvin))")?.name ?? "Blanc \(Int(kelvin)) K"
        }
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
