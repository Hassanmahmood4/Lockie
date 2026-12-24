import SwiftUI

/// The glass panel: artwork, title and artist, progress, and controls.
struct CompactPlayer: View {
    let spotify: any SpotifyServicing
    let volume: any VolumeServicing
    let scale: CGFloat
    let artworkNamespace: Namespace.ID
    let glassNamespace: Namespace.ID
    let matchesArtwork: Bool
    let onArtworkTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.playerPaused) private var paused

    var body: some View {
        let track = spotify.playback.track
        let side = AmbientLayout.thumbnailSide * scale
        let tint = PlayerTint.color(from: spotify.artworkAccent)

        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 11 * scale) {
                Button(action: onArtworkTap) {
                    ArtworkImage(image: spotify.artwork)
                        .matchedArtwork(id: "artwork", in: artworkNamespace, enabled: matchesArtwork)
                        .frame(width: side, height: side)
                        .scaleEffect(paused ? PausedLook.artworkScale : 1)
                        .opacity(paused ? 0.85 : 1)
                        .animation(PausedLook.animation, value: paused)
                }
                .buttonStyle(.plain)
                .zIndex(1)
                .accessibilityLabel("Show large artwork")

                Group {
                VStack(alignment: .leading, spacing: 3 * scale) {
                    Text(track?.name.nonEmpty ?? "Unknown Track")
                        .font(.system(size: 14 * scale, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(track?.artist.nonEmpty ?? "Unknown Artist")
                        .font(.system(size: 12 * scale))
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "waveform")
                    .font(.system(size: 15 * scale, weight: .semibold))
                    .foregroundStyle(PlayerTint.plain)
                    .accessibilityHidden(true)
                }
                .modifier(PanelContentFade())
                .modifier(PausedContent())
            }

            PlayerControls(spotify: spotify, volume: volume, scale: scale, symbolSize: 17, tint: tint)
                .padding(.top, 6 * scale)
                .modifier(PanelContentFade())
        }
        .padding(.horizontal, 16 * scale)
        .padding(.vertical, 14 * scale)
        .frame(
            width: AmbientLayout.compactPanelSize.width * scale,
            height: AmbientLayout.compactPanelSize.height * scale
        )
        .glassEffect(.clear.tint(.black.opacity(AmbientLayout.panelTint)), in: .rect(cornerRadius: AmbientLayout.compactPanelRadius * scale))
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

/// Text and buttons inside a player panel fade in alongside the movement,
/// while the glass panel itself morphs. Immediate with Reduce Motion.
struct PanelContentFade: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .onAppear {
                withAnimation(AmbientMotion.contentFade) { shown = true }
            }
    }
}

/// The one movement used between the two player views: Apple's smooth
/// spring, which settles without any bounce, like system transitions.
enum AmbientMotion {
    static let layoutChange = Animation.smooth(duration: 0.5)
    static let contentFade = Animation.easeOut(duration: 0.3).delay(0.12)
}

/// Dims the title and artist smoothly while paused. The progress bar and
/// buttons stay clear, so Play is easy to find.
struct PausedContent: ViewModifier {
    @Environment(\.playerPaused) private var paused

    func body(content: Content) -> some View {
        content
            .opacity(paused ? PausedLook.contentOpacity : 1)
            .animation(PausedLook.animation, value: paused)
    }
}

/// Colours in the players. The loop button, when on, takes the cover's own hue
/// and saturation; only dark colours are lifted, so they stay visible on the
/// dark glass. Covers with no real colour give white.
enum PlayerTint {
    /// The waveform, the progress bar and the volume bar (the user's choice).
    static let plain = Color.white.opacity(0.9)

    static func color(from accent: Color?) -> Color {
        guard let accent else { return .white }
        let resolved = NSColor(accent).usingColorSpace(.sRGB) ?? .white
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        resolved.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        guard saturation > 0.08 else { return .white }
        return Color(hue: hue, saturation: saturation, brightness: max(brightness, 0.85))
    }
}
