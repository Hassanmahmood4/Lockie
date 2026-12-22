import SwiftUI

/// The glass panel: artwork, title and artist, progress, and controls.
struct CompactPlayer: View {
    let spotify: any SpotifyServicing
    let scale: CGFloat
    let artworkNamespace: Namespace.ID
    let glassNamespace: Namespace.ID
    let matchesArtwork: Bool
    /// True when the artwork is arriving back from the big view: it lands a
    /// little lifted, then settles into the panel.
    let landsLifted: Bool
    let onLanded: () -> Void
    /// Returns false if the layout cannot change (for example in a preview).
    let onArtworkTap: () -> Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lift: CGFloat

    /// How far the thumbnail rises before it flies up, and where it lands.
    static let liftScale: CGFloat = 1.1

    init(
        spotify: any SpotifyServicing,
        scale: CGFloat,
        artworkNamespace: Namespace.ID,
        glassNamespace: Namespace.ID,
        matchesArtwork: Bool,
        landsLifted: Bool = false,
        onLanded: @escaping () -> Void = {},
        onArtworkTap: @escaping () -> Bool
    ) {
        self.spotify = spotify
        self.scale = scale
        self.artworkNamespace = artworkNamespace
        self.glassNamespace = glassNamespace
        self.matchesArtwork = matchesArtwork
        self.landsLifted = landsLifted
        self.onLanded = onLanded
        self.onArtworkTap = onArtworkTap
        _lift = State(initialValue: landsLifted ? Self.liftScale : 1)
    }

    private var isLifted: Bool { lift > 1 }

    /// Lift first, then hand over to the big view, which grows from the
    /// lifted size so there is no jump.
    private func grow() {
        guard !reduceMotion else {
            _ = onArtworkTap()
            return
        }
        withAnimation(.easeOut(duration: 0.15)) { lift = Self.liftScale }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            if !onArtworkTap() {
                withAnimation(.spring(duration: 0.3)) { lift = 1 }
            }
        }
    }

    var body: some View {
        let track = spotify.playback.track
        let side = AmbientLayout.thumbnailSide * scale

        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 11 * scale) {
                Button(action: grow) {
                    ArtworkImage(image: spotify.artwork)
                        .matchedArtwork(id: "artwork", in: artworkNamespace, enabled: matchesArtwork)
                        // The lifted size is the real frame, so the hand-over
                        // to the big view starts exactly where this ends.
                        .frame(width: side * lift, height: side * lift)
                        .shadow(color: .black.opacity(isLifted ? 0.4 : 0), radius: 14 * scale, y: 6 * scale)
                        .frame(width: side, height: side)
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
                    .font(.system(size: 13 * scale, weight: .medium))
                    .foregroundStyle(.secondary)
                    .symbolEffect(
                        .variableColor.iterative,
                        options: .repeating,
                        isActive: spotify.playback.state == .playing && !reduceMotion && !PowerSource.prefersSaving
                    )
                    .accessibilityHidden(true)
                }
                .opacity(isLifted ? 0.5 : 1)
                .modifier(PanelContentFade())
            }

            Group {
                ProgressRow(spotify: spotify, scale: scale)
                    .padding(.top, 6 * scale)

                TransportControls(spotify: spotify, scale: scale, symbolSize: 17)
                    .padding(.top, 2 * scale)
            }
            .opacity(isLifted ? 0.5 : 1)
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
        .task {
            // Arriving from the big view: settle into the panel once the
            // flight has nearly finished.
            guard landsLifted else { return }
            try? await Task.sleep(for: .milliseconds(480))
            withAnimation(.spring(duration: 0.4, bounce: 0.25)) { lift = 1 }
            onLanded()
        }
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

/// Text and buttons inside a player panel fade in just after the panel
/// appears, while the artwork and glass are already moving, so the change
/// reads as one calm movement. Immediate with Reduce Motion.
struct PanelContentFade: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .onAppear {
                withAnimation(.easeOut(duration: 0.3).delay(0.2)) { shown = true }
            }
    }
}
