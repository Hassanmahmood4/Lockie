import AppKit
import AVFoundation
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
    /// True when the picture's file was moved, deleted or cannot be read.
    var isFileUnavailable: Bool { get }
    /// True when macOS surely shows this same still picture on the lock
    /// screen. False for aerials, pictures that change during the day and
    /// other apps' live wallpapers, where a cut-out would not line up.
    var matchesLockScreen: Bool { get }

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
    private(set) var isFileUnavailable = false
    private(set) var matchesLockScreen = false

    @ObservationIgnored private var loadedKey: String?
    @ObservationIgnored private var request = 0
    @ObservationIgnored private var captureTask: Task<Void, Never>?
    @ObservationIgnored private var observers = 0
    @ObservationIgnored private var watcher: WallpaperWatcher?
    @ObservationIgnored private var spaceObserver: NSObjectProtocol?

    func refresh() {
        guard let screen = NSScreen.screens.first else { return }
        let workspace = NSWorkspace.shared
        let systemURL = workspace.desktopImageURL(for: screen)
        let options = workspace.desktopImageOptions(for: screen) ?? [:]
        let displayID = Self.displayID(of: screen)

        scaling = Self.scaling(from: options)
        fillColor = options[.fillColor] as? NSColor ?? .black

        let pixels = Int(max(screen.frame.width, screen.frame.height) * screen.backingScaleFactor)
        let loaded = loadedKey
        request += 1
        let current = request

        Task {
            let result = await Task.detached(priority: .userInitiated) {
                await Self.load(systemURL: systemURL, displayID: displayID, pixels: pixels, unless: loaded)
            }.value
            // Nil means nothing changed.
            guard let result, self.request == current else { return }
            // With no picture at all, try again next time.
            self.loadedKey = result.image != nil ? result.key : nil
            self.imageURL = result.url
            // Keep the previous picture until a capture replaces it, so no
            // plain colour shows in between.
            if result.image != nil || result.url == nil || !WallpaperCapture.isAllowed {
                self.image = result.image
                self.tint = result.rgb.map(Self.clockTint)
            }
            self.isFileUnavailable = !result.opened && result.url != nil
            self.matchesLockScreen = result.image != nil && result.isStill
            if self.isFileUnavailable, result.image == nil, let url = result.url {
                self.captureOnce(url)
            }
        }
    }

    /// Saves one picture of the desktop when the wallpaper has no file and no
    /// copy yet. Does nothing without the Screen Recording permission.
    private func captureOnce(_ url: URL) {
        guard captureTask == nil, WallpaperCapture.isAllowed, Self.currentSpaceShows(url) else { return }
        captureTask = Task {
            // Let macOS finish fading to the new wallpaper.
            try? await Task.sleep(for: .seconds(2))
            var saved = false
            var tried = false
            if Self.currentSpaceShows(url), let screen = NSScreen.screens.first, let displayID = Self.displayID(of: screen) {
                tried = true
                if let picture = await WallpaperCapture.capture(displayID: displayID, scale: screen.backingScaleFactor),
                   // The wallpaper or Space may have changed meanwhile.
                   Self.currentSpaceShows(url) {
                    await Task.detached(priority: .utility) { WallpaperCopies().save(picture, for: url) }.value
                    saved = FileManager.default.fileExists(atPath: WallpaperCopies().location(for: url).path)
                }
            }
            self.captureTask = nil
            if saved {
                self.refresh()
            } else if tried, Self.currentSpaceShows(url) {
                // Do not leave an old wallpaper up. Wait for the next change
                // instead of trying forever.
                self.image = nil
                self.tint = nil
            } else if !Self.currentSpaceShows(url) {
                // Changed again while waiting: handle the newer one.
                self.refresh()
            }
        }
    }

    /// False while a full-screen app's Space shows an older wallpaper.
    private static func currentSpaceShows(_ url: URL) -> Bool {
        guard let screen = NSScreen.screens.first, let displayID = displayID(of: screen) else { return false }
        return NSWorkspace.shared.desktopImageURL(for: screen)?.path == url.path
            && WallpaperStore.imageURL(forDisplay: displayID)?.path == url.path
    }

    private static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    private struct LoadResult: Sendable {
        let key: String
        let url: URL?
        let image: CGImage?
        let rgb: ArtworkTint.RGB?
        /// False when the file is gone or unreadable, even if a copy shows.
        let opened: Bool
        /// See `matchesLockScreen`.
        let isStill: Bool
    }

    nonisolated private static func load(systemURL: URL?, displayID: CGDirectDisplayID?, pixels: Int, unless loaded: String?) async -> LoadResult? {
        // The picture chosen last, from the wallpaper store. The system's
        // answer is only the fallback: while another app is full screen, it
        // gives that Space's old picture, not the desktop's.
        let stored = displayID.flatMap(WallpaperStore.imageURL(forDisplay:))
        let url = stored ?? systemURL
        // The store is rewritten on every Space change, so its own date is
        // not part of the key.
        let key = "\(url?.path ?? "")|\(modified(url))|\(pixels)"
        guard key != loaded else { return nil }

        let copies = WallpaperCopies()
        var original: CGImage?
        if let url {
            original = url.pathExtension.lowercased() == "mov"
                ? await firstFrame(of: url, maxPixels: pixels)
                : decode(url, maxPixels: pixels)
        }
        if let url, let original { copies.save(original, for: url) }
        let image = original ?? url.flatMap { decode(copies.location(for: $0), maxPixels: pixels) }
        if let url, original == nil, image != nil { copies.touch(url) }
        return LoadResult(key: key, url: url, image: image, rgb: image.flatMap(ArtworkTint.tint(from:)), opened: original != nil, isStill: stored.map(isStill) ?? false)
    }

    /// Follows the wallpaper for as long as the app runs, so a picture is
    /// copied before its file can be moved or deleted. Costs nothing until
    /// the wallpaper store changes.
    func start() {
        refresh()
        startWatching()
    }

    private func startWatching() {
        guard watcher == nil else { return }
        watcher = WallpaperWatcher(folder: WallpaperStore.folder) { [weak self] in
            self?.refresh()
        }
    }

    func beginObserving() {
        observers += 1
        refresh()
        guard observers == 1 else { return }
        startWatching()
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
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        spaceObserver = nil
    }

    nonisolated private static func isStill(_ url: URL) -> Bool {
        guard url.pathExtension.lowercased() != "mov", !WallpaperStore.isAerial(url) else { return false }
        // Pictures that follow the time of day hold several in one file. A
        // file that is gone has only one, its copy.
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return true }
        return CGImageSourceGetCount(source) <= 1
    }

    nonisolated private static func modified(_ url: URL?) -> TimeInterval {
        guard let url, let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return 0 }
        return date.timeIntervalSince1970
    }

    /// A still from an aerial wallpaper. It never plays, to save energy.
    nonisolated private static func firstFrame(of url: URL, maxPixels: Int) async -> CGImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixels, height: maxPixels)
        return try? await generator.image(at: .zero).image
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
            // Once more, in case macOS or the picture's file was not ready.
            try? await Task.sleep(for: .seconds(2), tolerance: .seconds(1))
            guard !Task.isCancelled else { return }
            self.onChange()
        }
    }
}
