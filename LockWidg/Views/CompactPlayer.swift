import QuartzCore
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

                // Room for the waveform, which is drawn on top of the glass.
                Color.clear
                    .frame(width: 20 * scale, height: 14 * scale)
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
        // On top of the glass, not inside it: moving content inside the glass
        // makes the glass redraw every frame.
        .overlay(alignment: .topTrailing) {
            WaveformBars(
                color: NSColor(tint),
                isAnimating: spotify.playback.state == .playing
                    && !reduceMotion
                    && !ProcessInfo.processInfo.isLowPowerModeEnabled
            )
            .frame(width: 16 * scale, height: 14 * scale)
            .padding(.trailing, 20 * scale)
            .padding(.top, 14 * scale + (side - 14 * scale) / 2)
            .modifier(PanelContentFade())
            .modifier(PausedContent())
            .allowsHitTesting(false)
            .accessibilityHidden(true)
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

/// Four small bars that rise and fall while music plays.
///
/// Drawn with Core Animation, which runs in the system's renderer: the app
/// does no work per frame. A SwiftUI symbol effect inside the glass panel
/// made the app redraw every frame and cost about 45% CPU.
struct WaveformBars: NSViewRepresentable {
    let color: NSColor
    let isAnimating: Bool

    func makeNSView(context: Context) -> WaveformBarsView { WaveformBarsView() }

    func updateNSView(_ view: WaveformBarsView, context: Context) {
        view.update(color: color, animating: isAnimating)
    }
}

final class WaveformBarsView: NSView {
    private let bars = (0..<4).map { _ in CALayer() }
    /// Resting heights, as a share of the view's height.
    private let resting: [CGFloat] = [0.45, 0.8, 0.6, 0.35]
    private var animating = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for bar in bars {
            bar.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            layer?.addSublayer(bar)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        placeBars()
    }

    override func layout() {
        super.layout()
        placeBars()
    }

    private func placeBars() {
        let count = CGFloat(bars.count)
        let gap = bounds.width * 0.14
        let width = (bounds.width - gap * (count - 1)) / count
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, bar) in bars.enumerated() {
            bar.bounds = CGRect(x: 0, y: 0, width: width, height: bounds.height)
            bar.position = CGPoint(x: CGFloat(index) * (width + gap) + width / 2, y: bounds.midY)
            bar.cornerRadius = width / 2
            if !animating {
                bar.transform = CATransform3DMakeScale(1, resting[index], 1)
            }
        }
        CATransaction.commit()
    }

    func update(color: NSColor, animating newValue: Bool) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.6)
        for bar in bars { bar.backgroundColor = color.cgColor }
        CATransaction.commit()

        guard newValue != animating else { return }
        animating = newValue
        for (index, bar) in bars.enumerated() {
            if newValue {
                let bounce = CABasicAnimation(keyPath: "transform.scale.y")
                bounce.fromValue = 0.25
                bounce.toValue = 1
                // Different speeds, so the bars never move in step.
                bounce.duration = [0.42, 0.55, 0.37, 0.48][index]
                bounce.autoreverses = true
                bounce.repeatCount = .infinity
                bounce.timeOffset = Double(index) * 0.13
                bounce.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                // A low frame rate is plenty for bars this small.
                bounce.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 24, preferred: 20)
                bar.add(bounce, forKey: "bounce")
            } else {
                bar.removeAnimation(forKey: "bounce")
                bar.transform = CATransform3DMakeScale(1, resting[index], 1)
            }
        }
    }
}
