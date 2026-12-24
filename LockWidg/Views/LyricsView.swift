import AppKit
import SwiftUI

/// The line being sung, with dimmer lines around it.
///
/// Wakes only when the line changes: no timer and no movement in between. It
/// is not on glass, where anything that moves costs a lot of energy.
struct LyricsView: View {
    let lyrics: Lyrics
    let playback: SpotifyPlayback
    let settings: LyricsSettings
    let color: Color
    let scale: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.playerPaused) private var paused

    var body: some View {
        let box = settings.boxSize

        TimelineView(.explicit(lyrics.changes(during: playback))) { context in
            // A little ahead, as a wake-up at the exact time may round down.
            let current = lyrics.index(at: playback.position(at: context.date) + Lyrics.lead + 0.05) ?? -1

            LyricsLines(
                lyrics: lyrics,
                current: current,
                style: LyricsLinesView.Style(settings: settings, color: NSColor(color), scale: scale),
                moves: !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Lyrics")
            .accessibilityValue(lyrics.text(current))
        }
        .frame(width: box.width * scale, height: box.height * scale)
        .opacity(paused ? PausedLook.contentOpacity : 1)
        .animation(PausedLook.animation, value: paused)
        .allowsHitTesting(false)
    }
}

private struct LyricsLines: NSViewRepresentable {
    let lyrics: Lyrics
    let current: Int
    let style: LyricsLinesView.Style
    let moves: Bool

    func makeNSView(context: Context) -> LyricsLinesView { LyricsLinesView() }

    func updateNSView(_ view: LyricsLinesView, context: Context) {
        view.show(lyrics, current: current, style: style, moves: moves)
    }
}

/// Draws each line once, as a picture in its own layer. When the line changes,
/// Core Animation slides, scales and fades those pictures in the window
/// server, so LockWidg itself does no work while they move.
final class LyricsLinesView: NSView {
    struct Style: Equatable {
        var settings: LyricsSettings
        var color: NSColor
        var scale: CGFloat
    }

    struct Place: Equatable {
        /// Upwards from the middle of the view, to the middle of the line.
        var offset: CGFloat
        var scale: CGFloat
        var opacity: Float
    }

    private struct Row {
        let layer: CALayer
        let height: CGFloat
    }

    static let smallScale: CGFloat = 0.8
    static let duration: CFTimeInterval = 0.55
    /// Room in the pictures for the soft shadow.
    private static let padding: CGFloat = 16

    private var rows: [Int: Row] = [:]
    private var lyrics: Lyrics?
    private var style: Style?
    private(set) var current = 0
    private var drawnSize = CGSize.zero
    private var drawnPixels: CGFloat = 0
    private var moves = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ lyrics: Lyrics, current: Int, style: Style, moves: Bool) {
        let isSame = lyrics == self.lyrics && style == self.style && drawnSize == bounds.size && drawnPixels == pixels
        if isSame, current == self.current { return }
        let step = abs(current - self.current)
        self.lyrics = lyrics
        self.style = style
        self.current = current
        self.moves = moves
        // After a jump, for example when the song was dragged, the lines in
        // between are not there to slide.
        arrange(redraw: !isSame, slides: isSame && step == 1 && moves, fades: isSame)
    }

    override func layout() {
        super.layout()
        if lyrics != nil, drawnSize != bounds.size { arrange(redraw: true, slides: false, fades: false) }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if lyrics != nil, drawnPixels != pixels { arrange(redraw: true, slides: false, fades: false) }
    }

    private var pixels: CGFloat { window?.backingScaleFactor ?? 2 }

    private func arrange(redraw: Bool, slides: Bool, fades: Bool) {
        guard let lyrics, let style, let root = layer, bounds.width > 0, bounds.height > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        if redraw {
            rows.values.forEach { $0.layer.removeFromSuperlayer() }
            rows.removeAll()
            drawnSize = bounds.size
            drawnPixels = pixels
        } else if !slides, fades {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.3
            root.add(fade, forKey: "fade")
        }

        // One more on each side, hidden, so the next one can slide in.
        let around = style.settings.lineCount / 2 + 1
        let wanted = current - around...current + around
        var new: Set<Int> = []
        for index in wanted where rows[index] == nil {
            new.insert(index)
            let row = draw(lyrics.text(index), style: style)
            rows[index] = row
            root.addSublayer(row.layer)
        }

        // The old outermost line still fades out before it is removed.
        let kept = current - around - 1...current + around + 1
        for (index, row) in rows where !(slides ? kept : wanted).contains(index) {
            row.layer.removeFromSuperlayer()
            rows[index] = nil
        }

        let heights = rows.mapValues(\.height)
        let places = Self.places(heights: heights, current: current, visible: around - 1, gap: gap(style), boxHeight: bounds.height)
        for (index, place) in places {
            guard let row = rows[index] else { continue }
            // A new one waits, hidden, in its place. Its layer has not been
            // anywhere yet, so sliding would send it across the others.
            move(row.layer, to: place, animated: slides && !new.contains(index))
        }
    }

    private func gap(_ style: Style) -> CGFloat { style.settings.size * 0.5 * style.scale }

    /// The current line is always exactly in the middle, however many rows it
    /// has, so it never shifts on its own. Lines that would leave the box are
    /// hidden, so they never cover anything else.
    static func places(heights: [Int: CGFloat], current: Int, visible: Int, gap: CGFloat, boxHeight: CGFloat) -> [Int: Place] {
        guard let middle = heights[current] else { return [:] }
        var result = [current: Place(offset: 0, scale: 1, opacity: 1)]
        for direction in [1, -1] {
            var edge = middle / 2
            var index = current + direction
            while let full = heights[index] {
                let height = full * smallScale
                let offset = edge + gap + height / 2
                edge = offset + height / 2
                let distance = abs(index - current)
                let fits = distance <= visible && edge <= boxHeight / 2 + 0.5
                result[index] = Place(
                    offset: CGFloat(-direction) * offset, scale: smallScale,
                    opacity: fits ? (distance == 1 ? 0.45 : 0.28) : 0
                )
                index += direction
            }
        }
        return result
    }

    private func move(_ layer: CALayer, to place: Place, animated: Bool) {
        let position = CGPoint(x: anchorX * bounds.width, y: bounds.midY + place.offset)
        let transform = CATransform3DMakeScale(place.scale, place.scale, 1)
        if animated {
            // From where it is seen now, in case the last move is not over.
            let seen = layer.presentation() ?? layer
            animate(layer, "position", from: NSValue(point: seen.position), to: NSValue(point: position))
            animate(layer, "transform", from: NSValue(caTransform3D: seen.transform), to: NSValue(caTransform3D: transform))
            animate(layer, "opacity", from: seen.opacity, to: place.opacity)
        } else {
            layer.removeAllAnimations()
        }
        layer.position = position
        layer.transform = transform
        layer.opacity = place.opacity
    }

    private func animate(_ layer: CALayer, _ key: String, from: Any, to: Any) {
        let animation = CABasicAnimation(keyPath: key)
        animation.fromValue = from
        animation.toValue = to
        animation.duration = Self.duration
        // Starts softly and settles slowly.
        animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.35, 0, 0.1, 1)
        // Smooth, without asking a 120 Hz display for every frame.
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        layer.add(animation, forKey: key)
    }

    // MARK: Drawing

    private var anchorX: CGFloat {
        switch style?.settings.alignment ?? .left {
        case .left: 0
        case .centre: 0.5
        case .right: 1
        }
    }

    private func draw(_ text: String, style: Style) -> Row {
        let width = bounds.width
        let (string, height) = Self.fitted(text, style: style, width: width)
        let pad = Self.padding * style.scale
        let size = CGSize(width: width + 2 * pad, height: height + 2 * pad)

        let layer = CALayer()
        layer.contentsScale = pixels
        layer.bounds = CGRect(origin: .zero, size: size)
        // Scales from the side the text is aligned to.
        layer.anchorPoint = CGPoint(x: (pad + anchorX * width) / size.width, y: 0.5)
        layer.contents = picture(string, size: size, inset: pad, height: height, width: width)
        return Row(layer: layer, height: height)
    }

    private func picture(_ string: NSAttributedString, size: CGSize, inset: CGFloat, height: CGFloat, width: CGFloat) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: Int((size.width * pixels).rounded(.up)), height: Int((size.height * pixels).rounded(.up)),
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.scaleBy(x: pixels, y: pixels)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        string.draw(with: CGRect(x: inset, y: inset, width: width, height: height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        return context.makeImage()
    }

    /// At most two rows. Longer lines get smaller text, then an ellipsis.
    static func fitted(_ text: String, style: Style, width: CGFloat) -> (NSAttributedString, CGFloat) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = switch style.settings.alignment {
        case .left: .left
        case .centre: .center
        case .right: .right
        }
        paragraph.lineBreakMode = .byWordWrapping
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
        shadow.shadowBlurRadius = 6 * style.scale

        var result = (NSAttributedString(), CGFloat(0))
        for factor in [1, 0.9, 0.8, 0.7, 0.6] {
            let font = NSFont.systemFont(ofSize: style.settings.size * style.scale * factor, weight: .bold)
            let string = NSAttributedString(string: text, attributes: [
                .font: font, .foregroundColor: style.color, .paragraphStyle: paragraph, .shadow: shadow,
            ])
            let height = string.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin).height.rounded(.up)
            let twoRows = (2 * (font.ascender - font.descender + font.leading)).rounded(.up) + 1
            result = (string, min(height, twoRows))
            if height <= twoRows { break }
        }
        return result
    }
}
