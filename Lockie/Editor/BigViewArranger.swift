import SwiftUI

/// Boxes over the artwork, the player and the lyrics in the on-screen editor. Dragging one
/// moves it along the grid, which shows while dragging, and lines light up when it
/// is in line with something. Arrow keys move the focused one by one grid step.
struct BigViewArranger: View {
    let services: AmbientServices
    let size: CGSize
    @Binding var isDragging: Bool

    @State private var dragged: (item: BigViewItem, start: CGPoint)?
    /// The one the arrow keys moved last, so its lines show too.
    @State private var nudged: BigViewItem?
    @FocusState private var focused: BigViewItem?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var settings: AppSettings { services.settings }

    var body: some View {
        let scale = AmbientLayout(size: size).scale
        let layout = BigViewLayout(services: services, size: size)
        let frames = layout.frames(for: settings.bigViewPlacement)
        let showsPlayer = services.state.mode(for: services.spotify.playback, authorization: services.spotify.authorization) != .clock

        ZStack {
            if dragged != nil {
                GridDots(bounds: layout.bounds, scale: scale)
                    .transition(.opacity)
            }
            ForEach(BigViewItem.allCases, id: \.self) { item in
                if let frame = frames[item] {
                    let isEmpty = !showsPlayer || (item == .lyrics && services.lyrics.lyrics?.trackID != services.spotify.playback.track?.id)
                    box(item, frame: frame, layout: layout, scale: scale, isEmpty: isEmpty)
                }
            }
            if let moving = dragged?.item ?? nudged {
                AlignmentLines(guides: layout.guides(for: moving, in: frames), screenMiddle: layout.screenMiddle, scale: scale)
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .onChange(of: focused) { nudged = nil }
        .animation(.easeOut(duration: 0.15), value: dragged?.item)
        .onChange(of: dragged != nil) { _, dragging in isDragging = dragging }
        .onDisappear { isDragging = false }
    }

    private func box(_ item: BigViewItem, frame: CGRect, layout: BigViewLayout, scale: CGFloat, isEmpty: Bool) -> some View {
        let (title, corner): (String, CGFloat) = switch item {
        case .artwork: ("Artwork", 24)
        case .panel: ("Player", AmbientLayout.fullPanelRadius)
        case .lyrics: ("Lyrics", 16)
        }
        let radius = corner * scale
        let shape = RoundedRectangle(cornerRadius: radius)
        let active = dragged?.item == item || focused == item

        return shape
            // Without music there is nothing to see, so the box stands in.
            .fill(.white.opacity(isEmpty ? 0.12 : 0.001))
            .overlay {
                shape.strokeBorder(.white.opacity(active ? 0.95 : 0.5), style: StrokeStyle(lineWidth: active ? 2.5 : 1.5, dash: active ? [] : [6, 5]))
            }
            .overlay {
                if isEmpty { Text(title).font(.headline).foregroundStyle(.white.opacity(0.8)) }
            }
            .frame(width: frame.width * scale, height: frame.height * scale)
            .contentShape(shape)
            .focusable()
            .focusEffectDisabled()
            .focused($focused, equals: item)
            .pointerStyle(dragged?.item == item ? .grabActive : .grabIdle)
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    .onChanged { value in
                        if dragged?.item != item {
                            dragged = (item, CGPoint(x: frame.midX, y: frame.midY))
                        }
                        guard let start = dragged?.start else { return }
                        move(item, to: CGPoint(
                            x: start.x + value.translation.width / scale,
                            y: start.y + value.translation.height / scale
                        ), layout: layout)
                    }
                    .onEnded { _ in dragged = nil }
            )
            .onTapGesture { focused = item }
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                var centre = CGPoint(x: frame.midX, y: frame.midY)
                switch press.key {
                case .leftArrow: centre.x -= BigViewLayout.grid
                case .rightArrow: centre.x += BigViewLayout.grid
                case .upArrow: centre.y -= BigViewLayout.grid
                default: centre.y += BigViewLayout.grid
                }
                move(item, to: centre, layout: layout)
                nudged = item
                return .handled
            }
            .help("Drag to move")
            .accessibilityElement()
            .accessibilityLabel("\(title) position")
            .accessibilityHint("Use the arrow keys to move it")
            .position(x: size.width / 2 + frame.midX * scale, y: frame.midY * scale)
    }

    private func move(_ item: BigViewItem, to centre: CGPoint, layout: BigViewLayout) {
        let placement = layout.moving(item, to: centre, in: settings.bigViewPlacement)
        guard placement != settings.bigViewPlacement else { return }
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.18)) {
            settings.bigViewPlacement = placement
        }
    }
}

/// Faint lines through the middle of the screen, and a yellow one for
/// everything the moving item is in line with.
struct AlignmentLines: View {
    let guides: [BigViewLayout.Guide]
    let screenMiddle: CGFloat
    let scale: CGFloat

    var body: some View {
        Canvas { context, size in
            let line = { (guide: BigViewLayout.Guide) in
                var path = Path()
                switch guide.axis {
                case .vertical:
                    let x = size.width / 2 + guide.position * scale
                    path.move(to: CGPoint(x: x, y: guide.span.map { $0.lowerBound * scale } ?? 0))
                    path.addLine(to: CGPoint(x: x, y: guide.span.map { $0.upperBound * scale } ?? size.height))
                case .horizontal:
                    let y = guide.position * scale
                    path.move(to: CGPoint(x: guide.span.map { size.width / 2 + $0.lowerBound * scale } ?? 0, y: y))
                    path.addLine(to: CGPoint(x: guide.span.map { size.width / 2 + $0.upperBound * scale } ?? size.width, y: y))
                }
                return path
            }
            for axis in [BigViewLayout.Guide.Axis.vertical, .horizontal] {
                let centre = line(.init(axis: axis, position: axis == .vertical ? 0 : screenMiddle, span: nil))
                context.stroke(centre, with: .color(.white.opacity(0.4)), lineWidth: 1)
            }
            for guide in guides {
                // The dark edge keeps it visible on yellow artwork.
                context.stroke(line(guide), with: .color(.black.opacity(0.35)), lineWidth: 4)
                context.stroke(line(guide), with: .color(.yellow), lineWidth: 2)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The grid, as faint dots. Drawn once, not per frame.
private struct GridDots: View {
    let bounds: CGRect
    let scale: CGFloat

    var body: some View {
        Canvas { context, size in
            let step = BigViewLayout.grid
            var dots = Path()
            let columns = Int(bounds.maxX / step)
            // Lines up with the player's top edge.
            let first = AmbientLayout.fullPanelTop - (((AmbientLayout.fullPanelTop - bounds.minY) / step).rounded(.down)) * step
            for y in stride(from: first, through: bounds.maxY, by: step) {
                for column in -columns...columns {
                    let x = size.width / 2 + CGFloat(column) * step * scale
                    dots.addEllipse(in: CGRect(x: x - 1, y: y * scale - 1, width: 2, height: 2))
                }
            }
            context.fill(dots, with: .color(.white.opacity(0.35)))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
