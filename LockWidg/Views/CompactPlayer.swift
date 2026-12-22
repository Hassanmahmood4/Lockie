import SwiftUI

/// The glass panel: artwork, title and artist, progress, and controls.
struct CompactPlayer: View {
    let spotify: any SpotifyServicing
    let scale: CGFloat
    let artworkNamespace: Namespace.ID
    let glassNamespace: Namespace.ID
    let matchesArtwork: Bool
    let onArtworkTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let track = spotify.playback.track
        let side = AmbientLayout.thumbnailSide * scale

        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 14 * scale) {
                Button(action: onArtworkTap) {
                    ArtworkImage(image: spotify.artwork, cornerRatio: 0.16)
                        .matchedArtwork(id: "artwork", in: artworkNamespace, enabled: matchesArtwork)
                        .frame(width: side, height: side)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Show large artwork")

                VStack(alignment: .leading, spacing: 3 * scale) {
                    Text(track?.name.nonEmpty ?? "Unknown Track")
                        .font(.system(size: 17 * scale, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(track?.artist.nonEmpty ?? "Unknown Artist")
                        .font(.system(size: 15 * scale))
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "waveform")
                    .font(.system(size: 16 * scale, weight: .medium))
                    .foregroundStyle(.secondary)
                    .symbolEffect(
                        .variableColor.iterative,
                        options: .repeating,
                        isActive: spotify.playback.state == .playing && !reduceMotion && !PowerSource.prefersSaving
                    )
                    .accessibilityHidden(true)
            }

            ProgressRow(spotify: spotify, scale: scale)
                .padding(.top, 10 * scale)

            TransportControls(spotify: spotify, scale: scale, symbolSize: 22)
                .padding(.top, 2 * scale)
        }
        .padding(.horizontal, 22 * scale)
        .padding(.vertical, 20 * scale)
        .frame(
            width: AmbientLayout.compactPanelSize.width * scale,
            height: AmbientLayout.compactPanelSize.height * scale
        )
        .glassEffect(.clear.tint(.black.opacity(0.34)), in: .rect(cornerRadius: AmbientLayout.compactPanelRadius * scale))
        .glassEffectID("panel", in: glassNamespace)
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

extension View {
    /// matchedGeometryEffect that can be turned off for Reduce Motion.
    @ViewBuilder
    func matchedArtwork(id: String, in namespace: Namespace.ID, enabled: Bool) -> some View {
        if enabled {
            matchedGeometryEffect(id: id, in: namespace)
        } else {
            self
        }
    }
}
