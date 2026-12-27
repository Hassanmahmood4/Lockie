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
    /// On the lock screen. See `LyricsLinesView.movesItself`.
    var movesItself = false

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
                moves: !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled,
                movesItself: movesItself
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
    let movesItself: Bool

    func makeNSView(context: Context) -> LyricsLinesView { LyricsLinesView() }

    func updateNSView(_ view: LyricsLinesView, context: Context) {
        view.movesItself = movesItself
        view.show(lyrics, current: current, style: style, moves: moves)
    }
}

/// Draws each line once, as a picture in its own layer. When the line changes,
/// Core Animation slides and fades those pictures in the window server, so
/// Lockie itself does no work while they move. They all keep one size: letters
/// that grow or shrink look distorted on the way.
final class LyricsLinesView: NSView {
    struct Style: Equatable {
        var settings: LyricsSettings
        var color: NSColor
        var scale: CGFloat
    }

    struct Place: Equatable {
        /// Upwards from the middle of the view, to the middle of the line.
        var offset: CGFloat
        var opacity: Float
    }

    private struct Row {
        let layer: CALayer
        let height: CGFloat
    }

    /// How long the slide takes to feel finished; the last bit settles softly.
    static let response: CGFloat = 0.75
    /// Room in the pictures for the soft shadow.
    private static let padding: CGFloat = 16

    private var rows: [Int: Row] = [:]
    private var lyrics: Lyrics?
    private var style: Style?
    private(set) var current = 0
    private var drawnSize = CGSize.zero
    private var drawnPixels: CGFloat = 0
    private var moves = false
    /// Gives each slide its own name, so a new one does not replace the last.
    private var slides = 0

    /// Moves the lines from here, frame by frame, instead of leaving it to the
    /// window server. On the lock screen the window server's own animation
    /// was not smooth (seen on macOS 27.2). It costs more, so only there.
    var movesItself = false

    private struct Slide {
        /// How far the line still had to go when the slide began.
        let offset: CGFloat
        let opacity: Float
        let start: CFTimeInterval
    }

    private struct Moving {
        let layer: CALayer
        let position: CGPoint
        let opacity: Float
        var slides: [Slide]
    }

    private var moving: [ObjectIdentifier: Moving] = [:]
    /// Runs only while a line slides.
    private var frames: CADisplayLink?
    var isSliding: Bool { !moving.isEmpty }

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
            stopSliding()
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
            moving[ObjectIdentifier(row.layer)] = nil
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
        var result = [current: Place(offset: 0, opacity: 1)]
        for direction in [1, -1] {
            var edge = middle / 2
            var index = current + direction
            while let height = heights[index] {
                let offset = edge + gap + height / 2
                edge = offset + height / 2
                let distance = abs(index - current)
                let fits = distance <= visible && edge <= boxHeight / 2 + 0.5
                result[index] = Place(
                    offset: CGFloat(-direction) * offset,
                    opacity: fits ? (distance == 1 ? 0.45 : 0.28) : 0
                )
                index += direction
            }
        }
        return result
    }

    private func move(_ layer: CALayer, to place: Place, animated: Bool) {
        // Rests on whole pixels, so the text stays sharp.
        let half = layer.bounds.height / 2
        let position = CGPoint(x: bounds.midX, y: wholePixels(bounds.midY + place.offset - half) + half)
        if animated, movesItself {
            slide(layer, to: position, opacity: place.opacity)
            return
        }
        moving[ObjectIdentifier(layer)] = nil
        if animated {
            let old = layer.position
            animate(layer, "position", from: NSValue(point: CGPoint(x: old.x - position.x, y: old.y - position.y)), to: NSValue(point: .zero))
            animate(layer, "opacity", from: layer.opacity - place.opacity, to: Float(0))
        } else {
            layer.removeAllAnimations()
        }
        layer.position = position
        layer.opacity = place.opacity
    }

    /// Adds the way still to go on top of the new place. A slide that starts
    /// before the last one is over blends with it, instead of stopping first.
    private func animate(_ layer: CALayer, _ key: String, from: Any, to: Any) {
        // A spring without bounce. It spreads the movement evenly over the
        // frames, where a steep curve made the lines seem to jump.
        let animation = CASpringAnimation(keyPath: key)
        let frequency = 2 * CGFloat.pi / Self.response
        animation.mass = 1
        animation.stiffness = frequency * frequency
        animation.damping = 2 * frequency
        animation.isAdditive = true
        animation.fromValue = from
        animation.toValue = to
        animation.duration = animation.settlingDuration
        let rate = Self.frameRate(screen: (window?.screen ?? .main)?.maximumFramesPerSecond)
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
        slides += 1
        layer.add(animation, forKey: "\(key) \(slides)")
    }

    // MARK: Moving without the window server

    private func slide(_ layer: CALayer, to position: CGPoint, opacity: Float) {
        let id = ObjectIdentifier(layer)
        let last = moving[id]
        let slide = Slide(
            offset: (last?.position.y ?? layer.position.y) - position.y,
            opacity: (last?.opacity ?? layer.opacity) - opacity,
            start: CACurrentMediaTime()
        )
        // Blends with a slide that is not over yet, like the one above.
        moving[id] = Moving(layer: layer, position: position, opacity: opacity, slides: (last?.slides ?? []) + [slide])
        guard frames == nil, window != nil else { return }
        let link = displayLink(target: self, selector: #selector(nextFrame))
        let rate = Self.frameRate(screen: window?.screen?.maximumFramesPerSecond)
        link.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
        link.add(to: .main, forMode: .common)
        frames = link
    }

    @objc private func nextFrame(_ link: CADisplayLink) { place(at: link.targetTimestamp) }

    /// Puts every moving line where it belongs at that time.
    func place(at time: CFTimeInterval) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (id, var line) in moving {
            line.slides.removeAll { time - $0.start >= Self.slideLength }
            var position = line.position
            var opacity = line.opacity
            for slide in line.slides {
                let left = Self.remaining(after: time - slide.start)
                position.y += slide.offset * left
                opacity += slide.opacity * Float(left)
            }
            line.layer.position = position
            line.layer.opacity = opacity
            moving[id] = line.slides.isEmpty ? nil : line
        }
        CATransaction.commit()
        if moving.isEmpty { stopSliding() }
    }

    private func stopSliding() {
        moving.removeAll()
        frames?.invalidate()
        frames = nil
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        // The display link keeps this view alive until it is stopped.
        if newWindow == nil { place(at: .infinity) }
    }

    /// By then, less than a thousandth of the way is left.
    static let slideLength: CFTimeInterval = 1.2

    /// The share of the way still to go: the same spring as above.
    static func remaining(after time: CFTimeInterval) -> CGFloat {
        let progress = 2 * Double.pi / Double(response) * max(time, 0)
        return (1 + progress) * exp(-progress)
    }

    /// 60 frames a second, also on a 120 Hz screen. There, macOS could not
    /// always draw all 120, and dropping to 80 for one slide looked worse than
    /// a steady 60.
    static func frameRate(screen: Int?) -> Float {
        guard let screen, screen > 0 else { return 60 }
        return Float(min(screen, 60))
    }

    // MARK: Drawing

    private func wholePixels(_ length: CGFloat) -> CGFloat { (length * pixels).rounded() / pixels }

    private func draw(_ text: String, style: Style) -> Row {
        let width = bounds.width
        let (string, height) = Self.fitted(text, style: style, width: width)
        let pad = wholePixels(Self.padding * style.scale)
        // Whole pixels, or the picture would be stretched to fit its layer.
        let size = CGSize(width: wholePixels(width + 2 * pad), height: wholePixels(height + 2 * pad))

        let layer = CALayer()
        layer.contentsScale = pixels
        layer.bounds = CGRect(origin: .zero, size: size)
        layer.contents = picture(string, size: size, inset: pad, height: height, width: width)
        return Row(layer: layer, height: height)
    }

    private func picture(_ string: NSAttributedString, size: CGSize, inset: CGFloat, height: CGFloat, width: CGFloat) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: Int((size.width * pixels).rounded()), height: Int((size.height * pixels).rounded()),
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

    /// Always the same text size. Long lines wrap, up to three rows, then end
    /// with an ellipsis.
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

        let font = NSFont.systemFont(ofSize: style.settings.size * style.scale, weight: .bold)
        let string = NSAttributedString(string: text, attributes: [
            .font: font, .foregroundColor: style.color, .paragraphStyle: paragraph, .shadow: shadow,
        ])
        let height = string.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin).height.rounded(.up)
        // AppKit lays rows out at whole heights.
        let most = CGFloat(LyricsSettings.mostRows) * (font.ascender - font.descender + font.leading).rounded()
        return (string, min(height, most))
    }
}
