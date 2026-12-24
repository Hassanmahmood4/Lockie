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
            let current = lyrics.index(at: playback.position(at: context.date) + 0.05) ?? -1
            let around = settings.lineCount / 2

            VStack(alignment: horizontal, spacing: settings.size * 0.5 * scale) {
                ForEach(current - around...current + around, id: \.self) { index in
                    line(index, distance: abs(index - current))
                        .transition(.opacity)
                }
            }
            .frame(width: box.width * scale, height: box.height * scale, alignment: Alignment(horizontal: horizontal, vertical: .center))
            .animation(reduceMotion || PowerSource.prefersSaving ? nil : .easeInOut(duration: 0.3), value: current)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Lyrics")
            .accessibilityValue(text(current))
        }
        .opacity(paused ? PausedLook.contentOpacity : 1)
        .animation(PausedLook.animation, value: paused)
        .allowsHitTesting(false)
    }

    private func line(_ index: Int, distance: Int) -> some View {
        Text(text(index))
            .font(.system(size: settings.size * (distance == 0 ? 1 : 0.8) * scale, weight: .bold))
            .foregroundStyle(color.opacity([1, 0.45, 0.28][min(distance, 2)]))
            .multilineTextAlignment(settings.alignment == .left ? .leading : settings.alignment == .right ? .trailing : .center)
            .lineLimit(distance == 0 ? 2 : 1)
            .minimumScaleFactor(distance == 0 ? 0.6 : 0.8)
            .shadow(color: .black.opacity(0.3), radius: 6 * scale)
    }

    /// A blank keeps the current line in its place at the start and the end.
    private func text(_ index: Int) -> String {
        guard lyrics.lines.indices.contains(index) else { return " " }
        return lyrics.lines[index].text.nonEmpty ?? "♪"
    }

    private var horizontal: HorizontalAlignment {
        switch settings.alignment {
        case .left: .leading
        case .centre: .center
        case .right: .trailing
        }
    }
}
