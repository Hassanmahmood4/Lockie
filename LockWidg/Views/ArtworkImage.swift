import CoreImage
import SwiftUI

/// Album artwork that crossfades when the track changes.
struct ArtworkImage: View {
    let image: NSImage?
    var contentMode: ContentMode = .fill

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .id(ObjectIdentifier(image))
                    .transition(.opacity)
            } else {
                Rectangle()
                    .fill(.white.opacity(0.12))
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.system(size: 200))
                            .minimumScaleFactor(0.05)
                            .padding(24)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.6), value: image.map(ObjectIdentifier.init))
        .clipShape(ArtworkCorners())
    }
}

/// One corner rule for every artwork size: about 9 points on the thumbnail
/// and 24 on the large artwork. Because the radius follows the size, the
/// corners change smoothly while the artwork grows or shrinks, instead of
/// snapping between two shapes.
struct ArtworkCorners: Shape {
    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let radius = min(6 + side * 0.045, side / 2)
        return Path(roundedRect: rect, cornerRadius: radius, style: .continuous)
    }
}

/// The artwork filling the screen, softly blurred, with richer colour and a
/// gentle vignette: lighter around the big artwork, darker towards the edges.
///
/// Made once per song from a 640 pixel copy and scaled up, so it stays smooth
/// and costs nothing per frame.
struct ArtworkBackground: View {
    let image: NSImage?
    /// Where the big artwork sits, as a share of the screen.
    let focus: UnitPoint

    @State private var blurred: CGImage?

    var body: some View {
        Color.black
            .overlay {
                if let blurred {
                    Image(decorative: blurred, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                        // A little larger than the screen, so the softened
                        // edges of the blur never show.
                        .scaleEffect(1.15)
                        .saturation(1.35)
                        .id(ObjectIdentifier(blurred))
                        .transition(.opacity)
                }
            }
            .overlay {
                GeometryReader { proxy in
                    RadialGradient(
                        stops: [
                            .init(color: .black.opacity(AmbientLayout.backgroundCentreDim), location: 0),
                            .init(color: .black.opacity(AmbientLayout.backgroundEdgeDim), location: 1),
                        ],
                        center: focus,
                        startRadius: 0,
                        endRadius: max(proxy.size.width, proxy.size.height) * 0.75
                    )
                }
            }
            .animation(.easeInOut(duration: 0.6), value: blurred.map(ObjectIdentifier.init))
            .clipped()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task(id: image.map(ObjectIdentifier.init)) {
                guard let source = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                    blurred = nil
                    return
                }
                blurred = await BlurredArtwork.make(from: source, quality: .background)
            }
    }
}

/// A soft glow of the artwork's colours behind the big artwork, fading out
/// into the wallpaper, as if the artwork lights up the screen.
///
/// Uses a small blurred copy of the artwork, made once per song, so it costs
/// nothing per frame.
struct ArtworkGlow: View {
    let image: NSImage?
    let diameter: CGFloat

    @Environment(\.playerPaused) private var paused
    @State private var blurred: CGImage?

    var body: some View {
        ZStack {
            if let blurred {
                Image(decorative: blurred, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .id(ObjectIdentifier(blurred))
                    .transition(.opacity)
            }
        }
        .frame(width: diameter, height: diameter)
        // Brighter and richer than the artwork, so even dark covers give
        // off light rather than a shadow.
        .saturation(1.6)
        .brightness(0.18)
        .mask {
            RadialGradient(
                stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black.opacity(0.85), location: 0.35),
                    .init(color: .black.opacity(0.35), location: 0.68),
                    .init(color: .clear, location: 1),
                ],
                center: .center,
                startRadius: 0,
                endRadius: diameter / 2
            )
        }
        .opacity(paused ? 0.6 : 1)
        .animation(PausedLook.animation, value: paused)
        .animation(.easeInOut(duration: 0.6), value: blurred.map(ObjectIdentifier.init))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: image.map(ObjectIdentifier.init)) {
            guard let source = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                blurred = nil
                return
            }
            blurred = await BlurredArtwork.make(from: source)
        }
    }
}

enum BlurredArtwork {
    /// How large a copy is blurred, and how strongly. The glow needs little
    /// detail; the full-screen background needs a larger copy to stay smooth
    /// and clean once scaled up.
    enum Quality: String, Sendable {
        case glow
        case background

        var side: CGFloat { self == .glow ? 160 : 640 }
        /// Blur in pixels of the copy. The background's is about half the
        /// glow's strength on screen, so the artwork's shapes still show.
        var radius: Double { self == .glow ? 6 : 12 }
    }

    private static let cache = BlurCache()

    static func make(from source: CGImage, quality: Quality = .glow) async -> CGImage? {
        let key = "\(ObjectIdentifier(source).hashValue)-\(quality.rawValue)"
        if let cached = await cache.image(for: key) { return cached }
        let result = await Task.detached(priority: .userInitiated) { render(source, quality: quality) }.value
        if let result { await cache.store(result, for: key) }
        return result
    }

    nonisolated private static func render(_ source: CGImage, quality: Quality) -> CGImage? {
        let input = CIImage(cgImage: source)
        let shrink = quality.side / max(input.extent.width, input.extent.height, 1)
        let small = input.transformed(by: CGAffineTransform(scaleX: shrink, y: shrink))
        let extent = small.extent
        let output = small
            .clampedToExtent()
            .applyingGaussianBlur(sigma: quality.radius)
            .cropped(to: extent)
        return CIContext(options: [.cacheIntermediates: false]).createCGImage(output, from: extent)
    }
}

/// Keeps the last few blurred backgrounds, so switching views is instant.
private actor BlurCache {
    private var images: [(key: String, image: CGImage)] = []

    func image(for key: String) -> CGImage? {
        images.first { $0.key == key }?.image
    }

    func store(_ image: CGImage, for key: String) {
        images.removeAll { $0.key == key }
        images.append((key, image))
        if images.count > 4 { images.removeFirst() }
    }
}
