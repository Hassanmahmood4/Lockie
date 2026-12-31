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

    init(image: NSImage?, focus: UnitPoint) {
        self.image = image
        self.focus = focus
        // A window opened later, such as the editor, starts with the blur
        // already made, so it never shows an empty frame first.
        _blurred = State(initialValue: BlurredArtwork.cached(image))
    }

    var body: some View {
        // Clear until the blur is ready, so the wallpaper shows rather than
        // black; then the blur fades in.
        Color.clear
            .overlay {
                if let blurred {
                    ZStack {
                        Color.black
                        Image(decorative: blurred, scale: 1)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fill)
                            // A little larger than the screen, so the softened
                            // edges of the blur never show.
                            .scaleEffect(1.15)
                            .saturation(1.35)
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
                    .id(ObjectIdentifier(blurred))
                    .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.6), value: blurred.map(ObjectIdentifier.init))
            .clipped()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task(id: image.map(ObjectIdentifier.init)) {
                guard let image else {
                    blurred = nil
                    return
                }
                blurred = await BlurredArtwork.make(from: image)
            }
    }
}

enum BlurredArtwork {
    /// The longest side, in pixels, of the copy that is blurred. Large enough
    /// to stay smooth and clean once scaled up to the screen.
    nonisolated private static let side: CGFloat = 640
    /// Blur in pixels of the copy. Light, so the cover stays recognisable.
    nonisolated private static let radius: Double = 4

    /// The last few results, keyed by the artwork itself. A fresh CGImage
    /// is made from an NSImage on every request, so it cannot be the key.
    /// Holding the NSImage keeps its identity from being reused.
    @MainActor private static var cache: [(artwork: NSImage, image: CGImage)] = []

    /// A blur already made for this artwork, if any. Instant.
    @MainActor static func cached(_ artwork: NSImage?) -> CGImage? {
        guard let artwork else { return nil }
        return cache.first { $0.artwork === artwork }?.image
    }

    @MainActor static func make(from artwork: NSImage) async -> CGImage? {
        if let cached = cached(artwork) { return cached }
        guard let source = artwork.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let result = await Task.detached(priority: .userInitiated) { render(source) }.value
        if let result {
            cache.removeAll { $0.artwork === artwork }
            cache.append((artwork, result))
            // This song and the one before.
            if cache.count > 2 { cache.removeFirst() }
        }
        return result
    }

    nonisolated private static func render(_ source: CGImage) -> CGImage? {
        let input = CIImage(cgImage: source)
        let shrink = side / max(input.extent.width, input.extent.height, 1)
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
