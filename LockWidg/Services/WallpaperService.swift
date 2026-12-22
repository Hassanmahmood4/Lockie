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
    /// Follows wallpaper changes while a view is showing. Calls nest.
    func beginObserving()
    func endObserving()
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
    @ObservationIgnored private var observers = 0
    @ObservationIgnored private var watcher: WallpaperWatcher?
    @ObservationIgnored private var spaceObserver: NSObjectProtocol?

    /// What macOS reports when it does not know the real picture.
    nonisolated private static let placeholder = "/System/Library/CoreServices/DefaultDesktop.heic"

    func refresh() {
        guard let screen = NSScreen.screens.first else { return }
        let workspace = NSWorkspace.shared
        let systemURL = workspace.desktopImageURL(for: screen)
        let options = workspace.desktopImageOptions(for: screen) ?? [:]
        let displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value

        scaling = Self.scaling(from: options)
        fillColor = options[.fillColor] as? NSColor ?? .black

        let pixels = Int(max(screen.frame.width, screen.frame.height) * screen.backingScaleFactor)
        let key = "\(systemURL?.path ?? "")|\(Self.modified(systemURL))|\(Self.modified(WallpaperStore.indexURL))|\(pixels)"
        guard key != loadedKey else { return }
        loadedKey = key

        Task {
            let (url, decoded, rgb) = await Task.detached(priority: .utility) {
                // The system's answer, unless it is the placeholder; then the
                // wallpaper store's, which knows pictures set by other apps.
                var url = systemURL
                if url == nil || url?.path == Self.placeholder, let displayID,
                   let stored = WallpaperStore.imageURL(forDisplay: displayID) {
                    url = stored
                }
                let decoded = url.flatMap { Self.decode($0, maxPixels: pixels) }
                return (url, decoded, decoded.flatMap(ArtworkTint.tint(from:)))
            }.value
            guard self.loadedKey == key else { return }
            // Keep showing the last picture if a new one fails to load
            // half-way through being written.
            if decoded == nil, url != nil, self.image != nil { return }
            self.imageURL = url
            self.image = decoded
            self.tint = rgb.map(Self.clockTint)
        }
    }

    func beginObserving() {
        observers += 1
        refresh()
        guard observers == 1 else { return }
        watcher = WallpaperWatcher(folder: WallpaperStore.folder) { [weak self] in
            self?.refresh()
        }
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func endObserving() {
        guard observers > 0 else { return }
        observers -= 1
        guard observers == 0 else { return }
        watcher = nil
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        spaceObserver = nil
    }

    private static func modified(_ url: URL?) -> TimeInterval {
        guard let url, let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return 0 }
        return date.timeIntervalSince1970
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

/// Calls back on the main thread when the wallpaper store changes, with no
/// polling. The store is rewritten whole, so the folder is watched, and the
/// index file too in case it is written in place. Bursts are merged.
@MainActor
private final class WallpaperWatcher {
    private var folderSource: DispatchSourceFileSystemObject?
    private var fileSource: DispatchSourceFileSystemObject?
    private var pending: Task<Void, Never>?
    private let folder: URL
    private let onChange: @MainActor () -> Void

    init?(folder: URL, onChange: @escaping @MainActor () -> Void) {
        self.folder = folder
        self.onChange = onChange
        guard let source = watch(folder, events: .write) else { return nil }
        folderSource = source
        watchIndex()
    }

    isolated deinit {
        pending?.cancel()
        folderSource?.cancel()
        fileSource?.cancel()
    }

    private func watchIndex() {
        fileSource?.cancel()
        fileSource = watch(folder.appendingPathComponent("Index.plist"), events: [.write, .delete, .rename])
    }

    private func watch(_ url: URL, events: DispatchSource.FileSystemEvent) -> DispatchSourceFileSystemObject? {
        let descriptor = open(url.path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: events, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.changed() }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        return source
    }

    private func changed() {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self else { return }
            // A replaced file needs a fresh watch.
            self.watchIndex()
            self.onChange()
        }
    }
}
