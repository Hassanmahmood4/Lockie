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
    /// Size of the small copy that is blurred, in pixels.
    static let side = 160
    /// Blur radius in pixels of the small copy. About 60 points on a full
    /// screen once scaled up.
    static let radius: Double = 6

    private static let cache = BlurCache()

    static func make(from source: CGImage) async -> CGImage? {
        let key = ObjectIdentifier(source)
        if let cached = await cache.image(for: key) { return cached }
        let result = await Task.detached(priority: .userInitiated) { render(source) }.value
        if let result { await cache.store(result, for: key) }
        return result
    }

    nonisolated private static func render(_ source: CGImage) -> CGImage? {
        let input = CIImage(cgImage: source)
        let shrink = CGFloat(side) / max(input.extent.width, input.extent.height, 1)
        let small = input.transformed(by: CGAffineTransform(scaleX: shrink, y: shrink))
        let extent = small.extent
        let output = small
            .clampedToExtent()
            .applyingGaussianBlur(sigma: radius)
            .cropped(to: extent)
        return CIContext(options: [.cacheIntermediates: false]).createCGImage(output, from: extent)
    }
}

/// Keeps the last few blurred backgrounds, so switching views is instant.
private actor BlurCache {
    private var images: [(key: ObjectIdentifier, image: CGImage)] = []

    func image(for key: ObjectIdentifier) -> CGImage? {
        images.first { $0.key == key }?.image
    }

    func store(_ image: CGImage, for key: ObjectIdentifier) {
        images.removeAll { $0.key == key }
        images.append((key, image))
        if images.count > 3 { images.removeFirst() }
    }
}
