import AppKit
import SwiftUI

/// The lower part of both players: song position, buttons and volume.
struct PlayerControls: View {
    let spotify: any SpotifyServicing
    let volume: any VolumeServicing
    let scale: CGFloat
    let symbolSize: CGFloat
    let tint: Color

    var body: some View {
        VStack(spacing: 1 * scale) {
            ProgressRow(spotify: spotify, scale: scale, tint: tint)
            TransportControls(spotify: spotify, scale: scale, symbolSize: symbolSize, tint: tint)
            VolumeRow(service: volume, spotify: spotify, scale: scale)
        }
    }
}

/// How loud the music is: the Mac's volume times Spotify's own. It moves with
/// the keyboard's volume keys and with Spotify's slider on another device.
/// Always white, so it is not mistaken for the song's position.
struct VolumeRow: View {
    let service: any VolumeServicing
    let spotify: any SpotifyServicing
    let scale: CGFloat

    @State private var dragFraction: Double?

    var body: some View {
        let volume = Self.loudness(mac: service.volume, spotify: spotify.volume)

        HStack(spacing: 10 * scale) {
            Image(systemName: volume == 0 ? "speaker.slash.fill" : "speaker.fill")
                .contentTransition(.symbolEffect(.replace))
                .animation(.smooth(duration: 0.3), value: volume == 0)
                .frame(width: 44 * scale, alignment: .leading)
            ProgressBar(
                fraction: volume ?? 0,
                scale: scale,
                tint: .white.opacity(0.9),
                label: "Volume",
                isSmooth: true,
                // Heard while dragging, unlike a seek.
                dragFraction: Binding(
                    get: { dragFraction },
                    set: { value in
                        dragFraction = value
                        if let value { setVolume(value) }
                    }
                ),
                onSeek: { setVolume($0) }
            )
            Image(systemName: "speaker.wave.3.fill")
                .frame(width: 44 * scale, alignment: .trailing)
        }
        .font(.system(size: 11 * scale, weight: .medium))
        .foregroundStyle(.secondary)
        .disabled(volume == nil)
        .opacity(volume == nil ? 0.4 : 1)
    }

    static func loudness(mac: Double?, spotify: Double?) -> Double? {
        mac.map { $0 * (spotify ?? 1) }
    }

    /// The Mac's volume takes over. It is set first, so the music never gets
    /// louder than the bar shows.
    private func setVolume(_ value: Double) {
        service.setVolume(value)
        spotify.useFullVolume()
    }
}

/// Elapsed time, a progress bar that seeks when dragged, and remaining time.
struct ProgressRow: View {
    let spotify: any SpotifyServicing
    let scale: CGFloat
    /// Colour of the played part. White when nil.
    var tint: Color? = nil

    @State private var dragFraction: Double?

    var body: some View {
        let playback = spotify.playback
        let duration = playback.track?.duration ?? 0
        // Ticks once a second while playing. A periodic schedule wakes only at
        // its entries; an animation schedule would run every frame.
        let paused = playback.state != .playing || dragFraction != nil
        let interval: TimeInterval = paused ? 86_400 : 1

        TimelineView(.periodic(from: playback.positionDate, by: interval)) { context in
            let position = dragFraction.map { $0 * duration } ?? playback.position(at: context.date)
            let times = PlayerTime(position: position, duration: duration)

            HStack(spacing: 10 * scale) {
                Text(times.elapsed)
                    .frame(width: 44 * scale, alignment: .leading)
                ProgressBar(
                    fraction: duration > 0 ? position / duration : 0,
                    scale: scale,
                    tint: tint ?? .white.opacity(0.9),
                    dragFraction: $dragFraction
                ) { fraction in
                    spotify.seek(to: fraction * duration)
                }
                .disabled(duration <= 0)
                Text(times.remaining)
                    .frame(width: 44 * scale, alignment: .trailing)
            }
            .font(.system(size: 12 * scale, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
    }
}

/// Elapsed and remaining labels that always add up to the track length.
struct PlayerTime: Equatable {
    let elapsed: String
    let remaining: String

    init(position: TimeInterval, duration: TimeInterval) {
        let total = max(0, Int(duration.rounded()))
        let done = min(max(0, Int(position.rounded(.down))), total)
        elapsed = Self.format(done)
        remaining = "-" + Self.format(total - done)
    }

    static func format(_ seconds: Int) -> String {
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let rest = seconds % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, rest)
            : String(format: "%d:%02d", minutes, rest)
    }
}

private struct ProgressBar: View {
    let fraction: Double
    let scale: CGFloat
    let tint: Color
    var label = "Playback position"
    /// Glides to a new level. Not for the song, which moves every second:
    /// animating that inside the glass would cost energy all the time.
    var isSmooth = false
    @Binding var dragFraction: Double?
    let onSeek: (Double) -> Void

    @State private var isHovering = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Closer to the mouse while dragging, softer for the volume keys. A held
    /// key keeps one continuous movement, because springs carry on from where
    /// they are.
    private var glide: Animation? {
        guard isSmooth, !reduceMotion else { return nil }
        return .smooth(duration: dragFraction == nil ? 0.3 : 0.1)
    }

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            let shown = min(max(dragFraction ?? fraction, 0), 1)
            let active = dragFraction != nil || isHovering
            let barHeight = (active ? 10 : 6) * scale

            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.22))
                // Slides under the track's shape, so it empties completely
                // and keeps its round end at any level.
                Capsule().fill(tint)
                    .offset(x: -width * (1 - shown))
                    .animation(glide, value: shown)
                    .animation(.easeInOut(duration: 0.6), value: tint)
            }
            .frame(height: barHeight)
            .clipShape(Capsule())
            .frame(maxHeight: .infinity)
            .overlay {
                BarDragArea(
                    isEnabled: isEnabled,
                    onDrag: { dragFraction = $0 },
                    onEnd: { target in
                        onSeek(target)
                        // The service holds the new spot from here.
                        dragFraction = nil
                    }
                )
                // Easier to grab than the bar looks.
                .padding(.vertical, -5 * scale)
            }
            .onHover { isHovering = $0 }
            .animation(.easeOut(duration: 0.15), value: active)
        }
        .frame(height: 20 * scale)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(Int(fraction * 100)) percent")
    }
}

/// Follows the mouse along the progress bar.
///
/// An AppKit view, because a SwiftUI gesture misses the first press in a
/// window without keyboard focus: macOS spends it on focusing the window. The
/// lock screen window never gets focus, so there every drag was lost.
private struct BarDragArea: NSViewRepresentable {
    let isEnabled: Bool
    let onDrag: (Double) -> Void
    let onEnd: (Double) -> Void

    func makeNSView(context: Context) -> DragView { DragView() }

    func updateNSView(_ view: DragView, context: Context) {
        view.isEnabled = isEnabled
        view.onDrag = onDrag
        view.onEnd = onEnd
    }

    final class DragView: NSView {
        var isEnabled = true
        var onDrag: (Double) -> Void = { _ in }
        var onEnd: (Double) -> Void = { _ in }

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { isEnabled ? super.hitTest(point) : nil }
        override func mouseDown(with event: NSEvent) { onDrag(fraction(event)) }
        override func mouseDragged(with event: NSEvent) { onDrag(fraction(event)) }
        override func mouseUp(with event: NSEvent) { onEnd(fraction(event)) }

        private func fraction(_ event: NSEvent) -> Double {
            let x = convert(event.locationInWindow, from: nil).x
            return min(max(x / max(bounds.width, 1), 0), 1)
        }
    }
}

/// Previous, play/pause and next, with a loop button at the right.
struct TransportControls: View {
    let spotify: any SpotifyServicing
    let scale: CGFloat
    var symbolSize: CGFloat = 24
    var tint: Color? = nil

    var body: some View {
        let isPlaying = spotify.playback.state == .playing

        HStack(spacing: 0) {
            // Balances the loop button, so the main buttons stay centred.
            Color.clear.frame(width: 44 * scale, height: 44 * scale)
            Spacer(minLength: 0)
            HStack(spacing: 40 * scale) {
                button("Previous", symbol: "backward.fill") { await spotify.previousTrack() }
                button(isPlaying ? "Pause" : "Play", symbol: isPlaying ? "pause.fill" : "play.fill", large: true) {
                    await spotify.playPause()
                }
                .contentTransition(.symbolEffect(.replace.downUp.byLayer))
                .animation(.smooth(duration: 0.3), value: isPlaying)
                button("Next", symbol: "forward.fill") { await spotify.nextTrack() }
            }
            Spacer(minLength: 0)
            repeatButton
        }
        .foregroundStyle(.primary)
    }

    private var repeatButton: some View {
        let on = spotify.playback.repeating
        return Button(on ? "Turn Loop Off" : "Turn Loop On", systemImage: "repeat") {
            Task { await spotify.setRepeating(!on) }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .font(.system(size: symbolSize * scale * 0.82, weight: .semibold))
        .foregroundStyle(on ? AnyShapeStyle(tint ?? .white) : AnyShapeStyle(.secondary))
        .frame(width: 44 * scale, height: 44 * scale)
        .contentShape(Rectangle())
        .animation(.smooth(duration: 0.25), value: on)
        .accessibilityValue(on ? "On" : "Off")
    }

    private func button(
        _ title: String,
        symbol: String,
        large: Bool = false,
        action: @escaping @MainActor () async -> Void
    ) -> some View {
        Button(title, systemImage: symbol) {
            Task { await action() }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .font(.system(size: symbolSize * scale * (large ? 1.25 : 1)))
        .frame(width: 44 * scale, height: 44 * scale)
        .contentShape(Rectangle())
    }
}

extension EnvironmentValues {
    /// True while playback is paused, for the gentle paused look.
    @Entry var playerPaused = false
}

/// How the players look while paused: the artwork eases back a little and
/// the text dims, as in Apple's own music apps. The glass is left alone.
enum PausedLook {
    static let artworkScale: CGFloat = 0.9
    static let contentOpacity: Double = 0.6
    static let animation = Animation.smooth(duration: 0.45)
}
