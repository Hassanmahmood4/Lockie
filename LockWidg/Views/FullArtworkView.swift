import SwiftUI

/// The large artwork. Its bottom edge stays at 600.
struct LargeArtwork: View {
    let spotify: any SpotifyServicing
    let scale: CGFloat
    let side: CGFloat
    let artworkNamespace: Namespace.ID
    let matchesArtwork: Bool
    let onTap: () -> Void

    @Environment(\.playerPaused) private var paused

    var body: some View {
        Button(action: onTap) {
            ArtworkImage(image: spotify.artwork)
                .matchedArtwork(id: "artwork", in: artworkNamespace, enabled: matchesArtwork)
                .frame(width: side * scale, height: side * scale)
                .shadow(color: .black.opacity(paused ? 0.2 : 0.35), radius: (paused ? 16 : 30) * scale, y: (paused ? 6 : 12) * scale)
                .scaleEffect(paused ? PausedLook.artworkScale : 1)
                .opacity(paused ? 0.85 : 1)
                .animation(PausedLook.animation, value: paused)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show small player")
    }
}

/// The smaller glass panel under the large artwork, with no thumbnail.
struct FullPlayerControls: View {
    let spotify: any SpotifyServicing
    let scale: CGFloat
    let glassNamespace: Namespace.ID

    var body: some View {
        let track = spotify.playback.track
        let tint = PlayerTint.color(from: spotify.artworkAccent)
        let side = 22 * scale

        VStack(spacing: 0) {
            HStack(spacing: 8 * scale) {
                // Balances the waveform, so the title stays centred.
                Color.clear.frame(width: side, height: side)
                VStack(spacing: 2 * scale) {
                    Text(track?.name.nonEmpty ?? "Unknown Track")
                        .font(.system(size: 15 * scale, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(track?.artist.nonEmpty ?? "Unknown Artist")
                        .font(.system(size: 13 * scale))
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                Image(systemName: "waveform")
                    .font(.system(size: 15 * scale, weight: .semibold))
                    .foregroundStyle(tint)
                    .animation(.easeInOut(duration: 0.6), value: tint)
                    .frame(width: side, height: side)
                    .accessibilityHidden(true)
            }
            .modifier(PausedContent())

            ProgressRow(spotify: spotify, scale: scale, tint: tint)
                .padding(.top, 6 * scale)

            TransportControls(spotify: spotify, scale: scale, symbolSize: 20, showsRepeat: true, tint: tint)
        }
        .modifier(PanelContentFade())
        .padding(.horizontal, 20 * scale)
        .padding(.vertical, 14 * scale)
        .frame(
            width: AmbientLayout.fullPanelSize.width * scale,
            height: AmbientLayout.fullPanelSize.height * scale
        )
        .glassEffect(.clear.tint(.black.opacity(AmbientLayout.panelTint)), in: .rect(cornerRadius: AmbientLayout.fullPanelRadius * scale))
        .glassEffectID("panel", in: glassNamespace)
    }
}
