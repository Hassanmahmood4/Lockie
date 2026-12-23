import AppKit
import SwiftUI

/// The lower part of both players: the progress bar, or the volume bar for a
/// few seconds after the speaker button is pressed, and the buttons.
struct PlayerControls: View {
    let spotify: any SpotifyServicing
    let scale: CGFloat
    let symbolSize: CGFloat
    var spacing: CGFloat = 0
    let tint: Color

    @State private var showsVolume = false
    @State private var volumeDrag: Double?

    /// Changes with every use, which starts the time again.
    private struct Activity: Equatable {
        let shown: Bool
        let dragging: Bool
        let volume: Int?
    }

    var body: some View {
        let volume = spotify.playback.volume

        VStack(spacing: spacing) {
            ZStack {
                if showsVolume, volume != nil {
                    VolumeRow(spotify: spotify, scale: scale, tint: tint, dragFraction: $volumeDrag)
                        .transition(.opacity)
                } else {
                    ProgressRow(spotify: spotify, scale: scale, tint: tint)
                        .transition(.opacity)
                }
            }
            TransportControls(spotify: spotify, scale: scale, symbolSize: symbolSize, tint: tint, showsVolume: $showsVolume)
        }
        .animation(.easeOut(duration: 0.2), value: showsVolume)
        .task(id: Activity(shown: showsVolume, dragging: volumeDrag != nil, volume: volume)) {
            guard showsVolume, volumeDrag == nil else { return }
            try? await Task.sleep(for: .seconds(4), tolerance: .seconds(0.5))
            if !Task.isCancelled { showsVolume = false }
        }
    }
}

/// Spotify's own volume, laid out like the progress row.
struct VolumeRow: View {
    let spotify: any SpotifyServicing
    let scale: CGFloat
    let tint: Color
    @Binding var dragFraction: Double?

    var body: some View {
        let volume = spotify.playback.volume ?? 0

        HStack(spacing: 10 * scale) {
            Image(systemName: "speaker.fill")
                .frame(width: 44 * scale, alignment: .leading)
            ProgressBar(
                fraction: Double(volume) / 100,
                scale: scale,
                tint: tint,
                label: "Volume",
                // Heard while dragging, unlike a seek.
                dragFraction: Binding(
                    get: { dragFraction },
                    set: { value in
                        dragFraction = value
                        if let value { set(value) }
                    }
                ),
                onSeek: set
            )
            Text("\(volume)%")
                .frame(width: 44 * scale, alignment: .trailing)
        }
        .font(.system(size: 12 * scale, weight: .medium))
        .monospacedDigit()
        .foregroundStyle(.secondary)
    }

    private func set(_ fraction: Double) {
        spotify.setVolume(Int((fraction * 100).rounded()))
    }

    static func symbol(for volume: Int?) -> String {
        switch volume ?? 100 {
        case ...0: "speaker.slash.fill"
        case ..<34: "speaker.wave.1.fill"
        case ..<67: "speaker.wave.2.fill"
        default: "speaker.wave.3.fill"
        }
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
    @Binding var dragFraction: Double?
    let onSeek: (Double) -> Void

    @State private var isHovering = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            let shown = min(max(dragFraction ?? fraction, 0), 1)
            let active = dragFraction != nil || isHovering
            let barHeight = (active ? 10 : 6) * scale

            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.22))
                Capsule().fill(tint)
                    .frame(width: max(barHeight, width * shown))
                    .animation(.easeInOut(duration: 0.6), value: tint)
            }
            .frame(height: barHeight)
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

/// Volume, previous, play/pause, next and loop. The outer two are the same
/// width, so the main three stay centred.
struct TransportControls: View {
    let spotify: any SpotifyServicing
    let scale: CGFloat
    var symbolSize: CGFloat = 24
    var tint: Color? = nil
    @Binding var showsVolume: Bool

    var body: some View {
        let isPlaying = spotify.playback.state == .playing

        HStack(spacing: 0) {
            volumeButton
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

    private var volumeButton: some View {
        let volume = spotify.playback.volume
        return Button(showsVolume ? "Hide Volume" : "Show Volume", systemImage: VolumeRow.symbol(for: volume)) {
            showsVolume.toggle()
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .font(.system(size: symbolSize * scale * 0.82, weight: .semibold))
        .foregroundStyle(showsVolume ? AnyShapeStyle(tint ?? .white) : AnyShapeStyle(.secondary))
        .frame(width: 44 * scale, height: 44 * scale)
        .contentShape(Rectangle())
        .disabled(volume == nil)
        .accessibilityValue(volume.map { "\($0) percent" } ?? "Not available")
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
