import SwiftUI

/// Temporary plain-text view for step 3. The real players replace it in step 4.
struct SpotifyDebugView: View {
    let spotify: any SpotifyServicing
    let scale: CGFloat

    @State private var scrubPosition: TimeInterval?

    var body: some View {
        VStack(alignment: .leading, spacing: 10 * scale) {
            switch spotify.authorization {
            case .denied:
                Text("LockWidg is not allowed to control Spotify. Choose Open Automation Settings in the LockWidg menu.")
            case .notDetermined:
                Text("Choose Allow Spotify Access in the LockWidg menu.")
            case .unknown, .granted:
                details
            }
        }
        .font(.system(size: 15 * scale))
        .foregroundStyle(.white)
        .frame(width: 560 * scale, alignment: .leading)
    }

    @ViewBuilder
    private var details: some View {
        let playback = spotify.playback

        Text("State: \(playback.state.rawValue)")

        if let track = playback.track {
            HStack(alignment: .top, spacing: 14 * scale) {
                artwork
                VStack(alignment: .leading, spacing: 4 * scale) {
                    Text("Title: \(track.name.isEmpty ? "-" : track.name)")
                    Text("Artist: \(track.artist.isEmpty ? "-" : track.artist)")
                    Text("Album: \(track.album.isEmpty ? "-" : track.album)")
                    Text("Duration reported: \(track.rawDuration, format: .number) (read as \(Self.time(track.duration)))")
                        .foregroundStyle(.white.opacity(0.6))
                }
            }

            progress(for: playback, duration: track.duration)
            controls(for: playback)
        } else if playback.state != .notRunning {
            Text("No track details from Spotify.")
            controls(for: playback)
        }
    }

    private var artwork: some View {
        Group {
            if let image = spotify.artwork {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: 28 * scale))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.white.opacity(0.1))
            }
        }
        .frame(width: 84 * scale, height: 84 * scale)
        .clipShape(.rect(cornerRadius: 12 * scale))
    }

    @ViewBuilder
    private func progress(for playback: SpotifyPlayback, duration: TimeInterval) -> some View {
        // Ticks once a second only while playing and not scrubbing.
        let paused = playback.state != .playing || scrubPosition != nil
        TimelineView(.animation(minimumInterval: 1, paused: paused)) { context in
            let position = scrubPosition ?? playback.position(at: context.date)
            HStack {
                Text(Self.time(position)).monospacedDigit()
                Slider(
                    value: Binding(
                        get: { position },
                        set: { scrubPosition = $0 }
                    ),
                    in: 0...max(duration, 1)
                ) { editing in
                    guard !editing, let target = scrubPosition else { return }
                    Task {
                        await spotify.seek(to: target)
                        scrubPosition = nil
                    }
                }
                Text("-" + Self.time(max(0, duration - position))).monospacedDigit()
            }
        }
    }

    private func controls(for playback: SpotifyPlayback) -> some View {
        HStack(spacing: 16 * scale) {
            Button("Previous", systemImage: "backward.fill") { Task { await spotify.previousTrack() } }
            Button(
                playback.state == .playing ? "Pause" : "Play",
                systemImage: playback.state == .playing ? "pause.fill" : "play.fill"
            ) { Task { await spotify.playPause() } }
            Button("Next", systemImage: "forward.fill") { Task { await spotify.nextTrack() } }
        }
        .labelStyle(.iconOnly)
        .controlSize(.large)
    }

    static func time(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
