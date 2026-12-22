import AppKit
import SwiftUI

enum CutoutShape: String, CaseIterable, Identifiable {
    /// A rounded box around where the password field usually sits.
    case box
    /// Everything below the 780 line stays clear.
    case band

    var id: String { rawValue }
    var title: String {
        switch self {
        case .box: "Box Around Password Field"
        case .band: "Full-Width Band Below 780"
        }
    }

    /// The hole, in points, for a screen of the given size. Design numbers
    /// are for 1440 x 900 and scaled.
    func hole(in size: CGSize) -> CGRect {
        let scale = min(size.width / 1440, size.height / 900)
        switch self {
        case .box:
            let width = 460 * scale
            return CGRect(x: (size.width - width) / 2, y: 680 * scale, width: width, height: 200 * scale)
        case .band:
            return CGRect(x: 0, y: 780 * scale, width: size.width, height: size.height - 780 * scale)
        }
    }
}

struct TestView: View {
    let controller: LockScreenController
    let screenSize: CGSize

    private var scale: CGFloat { min(screenSize.width / 1440, screenSize.height / 900) }

    var body: some View {
        ZStack(alignment: .top) {
            if controller.showsImage {
                CutoutBackground(hole: controller.cutout.hole(in: screenSize), size: screenSize)
                    .transition(.opacity)
            }
            panel
                .padding(.top, 110 * scale)
        }
        .frame(width: screenSize.width, height: screenSize.height, alignment: .top)
        .animation(.default, value: controller.showsImage)
    }

    private var panel: some View {
        VStack(spacing: 16) {
            Text("LockWidg Lock Screen Test")
                .font(.headline)

            // Question 1: the window is visible and updating.
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(context.date, format: .dateTime.hour().minute().second())
                    .font(.system(size: 44, weight: .semibold))
                    .monospacedDigit()
            }
            if let shownAt = controller.shownAt {
                Text("Shown at \(shownAt.formatted(date: .omitted, time: .standard))")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            // Question 2: clicks.
            HStack {
                Button("Click Test") { controller.registerClick() }
                Text("Clicks: \(controller.clicks)")
                    .monospacedDigit()
            }

            // Question 3: Spotify while locked.
            HStack {
                Button("Play/Pause Spotify", systemImage: "playpause.fill") {
                    Task { await controller.playPause() }
                }
                Text(controller.spotifyStatus)
                    .lineLimit(1)
                    .frame(maxWidth: 200, alignment: .leading)
            }

            HStack {
                if controller.showsImage {
                    Button("Remove Image") { controller.hideImage(reason: "button") }
                }
                Button("Close") { controller.remove(reason: "close button") }
            }
        }
        .controlSize(.large)
        .padding(28)
        .frame(width: 440)
        // Question 4: real Liquid Glass, sampling whatever is behind.
        .glassEffect(controller.clearGlass ? .clear : .regular, in: .rect(cornerRadius: 34))
    }
}

/// Question 5: a full-screen image with a hole where the password field is.
private struct CutoutBackground: View {
    let hole: CGRect
    let size: CGSize

    var body: some View {
        ZStack {
            if let image = Self.wallpaper() {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .blur(radius: 40)
            } else {
                Color.indigo
            }
            Color.black.opacity(0.36)
        }
        .frame(width: size.width, height: size.height)
        .mask {
            HolePunch(hole: hole).fill(style: FillStyle(eoFill: true))
        }
        .overlay {
            // A faint outline so the hole is easy to see while testing.
            RoundedRectangle(cornerRadius: 24)
                .strokeBorder(.white.opacity(0.5), lineWidth: 1)
                .frame(width: hole.width, height: hole.height)
                .position(x: hole.midX, y: hole.midY)
        }
        .allowsHitTesting(false)
    }

    private static func wallpaper() -> NSImage? {
        guard let screen = NSScreen.screens.first,
              let url = NSWorkspace.shared.desktopImageURL(for: screen)
        else { return nil }
        return NSImage(contentsOf: url)
    }
}

private struct HolePunch: Shape {
    let hole: CGRect

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        path.addRoundedRect(in: hole, cornerSize: CGSize(width: 24, height: 24))
        return path
    }
}
