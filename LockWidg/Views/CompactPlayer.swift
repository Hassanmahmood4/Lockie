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
                    .frame(width: 22 * scale, height: 18 * scale)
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
            WaveformSymbol(
                color: NSColor(tint),
                pointSize: 17 * scale,
                isAnimating: spotify.playback.state == .playing
                    && !reduceMotion
                    && !ProcessInfo.processInfo.isLowPowerModeEnabled
            )
            .frame(width: 22 * scale, height: 18 * scale)
            .padding(.trailing, 16 * scale)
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

/// Apple's `waveform` symbol, filling bar by bar while music plays, as the
/// system's variable colour effect does.
///
/// A SwiftUI symbol effect redraws the app every frame (about 40% CPU here).
/// Instead, the system draws the symbol once at each fill level, and Core
/// Animation steps through those pictures in the system's renderer, so the
/// app does no work per frame.
struct WaveformSymbol: NSViewRepresentable {
    let color: NSColor
    let pointSize: CGFloat
    let isAnimating: Bool

    func makeNSView(context: Context) -> WaveformSymbolView { WaveformSymbolView() }

    func updateNSView(_ view: WaveformSymbolView, context: Context) {
        view.update(color: color, pointSize: pointSize, animating: isAnimating)
    }
}

final class WaveformSymbolView: NSView {
    private let symbol = CALayer()
    /// Fill levels, rising then falling, like the system's effect.
    private static let levels: [Double] = [0.2, 0.45, 0.7, 1, 0.7, 0.45]
    private static let fullIndex = 3
    private var key: String?
    private var frames: [CGImage] = []
    private var animating = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        symbol.contentsGravity = .center
        layer?.addSublayer(symbol)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        symbol.frame = bounds
        CATransaction.commit()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        key = nil
        render()
    }

    private var color = NSColor.white
    private var pointSize: CGFloat = 15

    func update(color: NSColor, pointSize: CGFloat, animating newValue: Bool) {
        self.color = color
        self.pointSize = pointSize
        let changed = render()
        guard changed || newValue != animating else { return }
        animating = newValue
        symbol.removeAnimation(forKey: "fill")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Still: fully drawn, as the plain symbol.
        symbol.contents = frames.indices.contains(Self.fullIndex) ? frames[Self.fullIndex] : nil
        CATransaction.commit()
        guard newValue, !frames.isEmpty else { return }
        let fill = CAKeyframeAnimation(keyPath: "contents")
        fill.values = frames
        fill.calculationMode = .discrete
        fill.duration = 1.2
        fill.repeatCount = .infinity
        // The picture changes five times a second; no need for more frames.
        fill.preferredFrameRateRange = CAFrameRateRange(minimum: 5, maximum: 10, preferred: 10)
        symbol.add(fill, forKey: "fill")
    }

    /// Draws the frames again if the colour, size or screen changed.
    @discardableResult
    private func render() -> Bool {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        let rgb = color.usingColorSpace(.sRGB) ?? .white
        let newKey = "\(rgb.redComponent),\(rgb.greenComponent),\(rgb.blueComponent)|\(pointSize)|\(scale)"
        guard newKey != key else { return false }
        key = newKey
        let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .bold)
            .applying(.init(paletteColors: [rgb]))
        frames = Self.levels.compactMap { level in
            guard let image = NSImage(systemSymbolName: "waveform", variableValue: level, accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration),
                let context = CGContext(
                    data: nil,
                    width: Int((image.size.width * scale).rounded(.up)),
                    height: Int((image.size.height * scale).rounded(.up)),
                    bitsPerComponent: 8,
                    bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )
            else { return nil }
            context.scaleBy(x: scale, y: scale)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            image.draw(in: CGRect(origin: .zero, size: image.size))
            NSGraphicsContext.restoreGraphicsState()
            return context.makeImage()
        }
        symbol.contentsScale = scale
        return true
    }
}
