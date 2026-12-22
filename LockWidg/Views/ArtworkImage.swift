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
struct ArtworkBackground: View {
    let image: NSImage?
    let scale: CGFloat

    var body: some View {
        // Color.clear takes the offered size; the filled image is drawn in
        // an overlay so it can never grow the layout beyond the screen.
        Color.black
            .overlay {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .blur(radius: 60 * scale, opaque: true)
                        .id(ObjectIdentifier(image))
                        .transition(.opacity)
                }
            }
            .overlay { Color.black.opacity(AmbientLayout.backgroundDim) }
        .animation(.easeInOut(duration: 0.6), value: image.map(ObjectIdentifier.init))
        .clipped()
        .allowsHitTesting(false)
    }
}
