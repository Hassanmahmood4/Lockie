import SwiftUI

/// Draws the full-screen view. Knows nothing about windows: OverlayWindow and,
/// later, LockScreenHost both host it.
///
/// Placeholder: the date and time, and Spotify as plain text. The real clock
/// comes in step 5 and the players in step 4.
struct AmbientView: View {
    let spotify: any SpotifyServicing

    var body: some View {
        GeometryReader { geometry in
            let scale = min(geometry.size.width / 1440, geometry.size.height / 900)

            // Updates once a minute, on the minute.
            TimelineView(.everyMinute) { context in
                VStack(spacing: 8 * scale) {
                    Text(context.date, format: .dateTime.weekday(.wide).month(.wide).day())
                        .font(.system(size: 24 * scale, weight: .medium))
                        .foregroundStyle(.white.opacity(0.8))
                    Text(context.date, format: .dateTime.hour().minute())
                        .font(.system(size: 140 * scale, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    SpotifyDebugView(spotify: spotify, scale: scale)
                        .padding(.top, 24 * scale)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(.black)
        .ignoresSafeArea()
    }
}

#Preview {
    AmbientView(spotify: FakeSpotifyService())
        .frame(width: 1440, height: 900)
}
