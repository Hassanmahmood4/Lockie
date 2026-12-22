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

/// The artwork filling the screen, softly blurred and darkened.
///
/// The blur is made once per artwork from a small copy, then scaled up. It
/// looks the same as blurring the full-screen image, but costs nothing per
/// frame, so transitions stay smooth and the battery is spared.
struct ArtworkBackground: View {
    let image: NSImage?
    let scale: CGFloat

    @State private var blurred: CGImage?

    var body: some View {
        // Color.black takes the offered size; the filled image is drawn in
        // an overlay so it can never grow the layout beyond the screen.
        Color.black
            .overlay {
                if let blurred {
                    Image(decorative: blurred, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                        .id(ObjectIdentifier(blurred))
                        .transition(.opacity)
                }
            }
            .overlay { Color.black.opacity(AmbientLayout.backgroundDim) }
            .animation(.easeInOut(duration: 0.6), value: blurred.map(ObjectIdentifier.init))
            .clipped()
            .allowsHitTesting(false)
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
