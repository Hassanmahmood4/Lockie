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
    @Environment(\.playerPaused) private var paused

    var body: some View {
        let track = spotify.playback.track
        let side = AmbientLayout.thumbnailSide * scale
        let tint = PlayerTint.color(from: spotify.artworkTint)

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
                    .foregroundStyle(tint)
                    .animation(.easeInOut(duration: 0.6), value: tint)
                    .accessibilityHidden(true)
                }
                .modifier(PanelContentFade())
                .modifier(PausedContent())
            }

            Group {
                ProgressRow(spotify: spotify, scale: scale, tint: tint)
                    .padding(.top, 6 * scale)

                TransportControls(spotify: spotify, scale: scale, symbolSize: 17, showsRepeat: true, tint: tint)
                    .padding(.top, 2 * scale)
            }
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

/// The artwork's colour for the small player's progress bar, waveform and
/// loop button: vivid enough to read as the artwork's colour, and bright
/// enough to stand out on the dark glass.
enum PlayerTint {
    static func color(from artwork: Color?) -> Color {
        guard let artwork else { return .white }
        let resolved = NSColor(artwork).usingColorSpace(.sRGB) ?? .white
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        resolved.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        // Grey artwork stays white rather than a muddy grey.
        guard saturation > 0.08 else { return .white }
        return Color(hue: hue, saturation: min(max(saturation * 1.6, 0.45), 0.75), brightness: max(brightness, 0.95))
    }
}
