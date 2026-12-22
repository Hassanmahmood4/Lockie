import AppKit
import ImageIO
import Observation
import SwiftUI

/// How macOS fits the desktop picture to the screen.
enum WallpaperScaling: Sendable {
    case fill
    case fit
    case stretch
    case center
}

@MainActor
protocol WallpaperServicing: AnyObject, Observable {
    var image: CGImage? { get }
    var imageURL: URL? { get }
    var scaling: WallpaperScaling { get }
    var fillColor: NSColor { get }
    /// A soft colour taken from the picture, for the clock.
    var tint: Color? { get }

    /// Reloads if the desktop picture changed. Call when a view appears.
    func refresh()
}

/// The desktop picture of the main display, decoded off the main thread at
/// screen size.
@MainActor
@Observable
final class WallpaperService: WallpaperServicing {
    private(set) var image: CGImage?
    private(set) var imageURL: URL?
    private(set) var scaling = WallpaperScaling.fill
    private(set) var fillColor = NSColor.black
    private(set) var tint: Color?

    @ObservationIgnored private var loadedKey: String?

    func refresh() {
        guard let screen = NSScreen.screens.first else { return }
        let workspace = NSWorkspace.shared
        let url = workspace.desktopImageURL(for: screen)
        let options = workspace.desktopImageOptions(for: screen) ?? [:]

        scaling = Self.scaling(from: options)
        fillColor = options[.fillColor] as? NSColor ?? .black

        let pixels = Int(max(screen.frame.width, screen.frame.height) * screen.backingScaleFactor)
        let modified = url.flatMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
        let key = "\(url?.path ?? "")|\(modified?.timeIntervalSince1970 ?? 0)|\(pixels)"
        guard key != loadedKey else { return }
        loadedKey = key
        imageURL = url

        guard let url else {
            image = nil
            tint = nil
            return
        }
        Task {
            let (decoded, rgb) = await Task.detached(priority: .utility) {
                let decoded = Self.decode(url, maxPixels: pixels)
                return (decoded, decoded.flatMap(ArtworkTint.tint(from:)))
            }.value
            guard self.loadedKey == key else { return }
            self.image = decoded
            self.tint = rgb.map(Self.clockTint)
        }
    }

    nonisolated private static func decode(_ url: URL, maxPixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Mostly white with a hint of the wallpaper, so the clock stands out
    /// against the very colours it was taken from.
    static func clockTint(_ rgb: ArtworkTint.RGB) -> Color {
        let color = NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
        let light = NSColor(hue: color.hueComponent, saturation: min(color.saturationComponent, 0.22), brightness: 1, alpha: 1)
        return Color(nsColor: light)
    }

    private static func scaling(from options: [NSWorkspace.DesktopImageOptionKey: Any]) -> WallpaperScaling {
        let raw = (options[.imageScaling] as? NSNumber)?.uintValue ?? NSImageScaling.scaleProportionallyUpOrDown.rawValue
        let clipping = (options[.allowClipping] as? NSNumber)?.boolValue ?? true
        switch NSImageScaling(rawValue: raw) {
        case .scaleAxesIndependently: return .stretch
        case .scaleNone: return .center
        default: return clipping ? .fill : .fit
        }
    }
}
