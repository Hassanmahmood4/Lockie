import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Screen-size copies of recent wallpapers.
///
/// macOS keeps showing a wallpaper after its file is moved or deleted, from a
/// private copy other apps cannot read. These copies let Lockie do the same.
struct WallpaperCopies: Sendable {
    var folder = URL.cachesDirectory
        .appendingPathComponent("io.github.hassanmahmood4.lockie/Wallpaper", isDirectory: true)
    /// A copy may be the only one left: System Settings still offers pictures
    /// whose files are gone. So many are kept, at about 0.5 to 2 MB each.
    static let standardLimit = 30
    var limit = standardLimit

    func save(_ image: CGImage, for original: URL) {
        let files = FileManager.default
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return }
        try? (data as Data).write(to: location(for: original), options: .atomic)
        removeOldest()
    }

    /// Where the copy of a picture is, whether or not it exists.
    func location(for original: URL) -> URL {
        let hash = SHA256.hash(data: Data(original.path.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(hash + ".jpg")
    }

    /// Marks a copy as just used, so the least recently used one goes first.
    func touch(_ original: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: location(for: original).path)
    }

    private func removeOldest() {
        let files = FileManager.default
        guard let copies = try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let newestFirst = copies.sorted { Self.modified($0) > Self.modified($1) }
        for old in newestFirst.dropFirst(limit) { try? files.removeItem(at: old) }
    }

    private static func modified(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }
}
