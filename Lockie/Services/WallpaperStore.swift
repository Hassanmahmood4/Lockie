import AppKit
import Foundation

/// Reads the desktop picture from the system's wallpaper store.
///
/// Undocumented. Since macOS 14, `NSWorkspace.desktopImageURL(for:)` can
/// report the default picture (`DefaultDesktop.heic`) when the wallpaper was
/// set through System Settings or by another app. The store at
/// `~/Library/Application Support/com.apple.wallpaper/Store/Index.plist` holds
/// the real choice. Its layout (seen on macOS 27.2):
///
///     SystemDefault, AllSpacesAndDisplays  -> entry
///     Displays[display UUID]               -> entry
///     Spaces[space UUID].Default           -> entry
///     Spaces[space UUID].Displays[UUID]    -> entry
///     entry.Desktop.LastSet                -> date
///     entry.Desktop.Content.Choices[0].Configuration
///         -> binary plist { url: { relative: "file:///..." } }
///            or { assetID: "..." } for Apple's aerials
///
/// `Linked` replaces `Desktop` when the screen saver uses the same picture.
///
/// The current Space is not public, so this takes the picture set most
/// recently for the display. Other apps' live wallpapers and anything
/// unexpected return nil, and the caller keeps the system's answer, rather
/// than an older picture that is no longer on the desktop.
enum WallpaperStore {
    /// The folder to watch for wallpaper changes.
    static let folder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/com.apple.wallpaper/Store", isDirectory: true)

    static var indexURL: URL { folder.appendingPathComponent("Index.plist") }

    /// Apple's aerial wallpapers: downloaded videos, and tiny still pictures.
    private static let aerials = folder.deletingLastPathComponent()
        .appendingPathComponent("aerials", isDirectory: true)

    nonisolated static func isAerial(_ url: URL) -> Bool {
        url.path.hasPrefix(aerials.path + "/")
    }

    /// The picture most recently set for the display. The file may be gone.
    nonisolated static func imageURL(forDisplay displayID: CGDirectDisplayID) -> URL? {
        guard let data = try? Data(contentsOf: indexURL) else { return nil }
        return imageURL(index: data, display: displayUUID(displayID))
    }

    /// The picture set most recently for the display in an index file.
    nonisolated static func imageURL(index data: Data, display: String?) -> URL? {
        guard let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }

        var entries: [Any?] = [root["SystemDefault"], root["AllSpacesAndDisplays"]]
        if let display {
            entries.append((root["Displays"] as? [String: Any])?[display])
        }
        for case let space as [String: Any] in (root["Spaces"] as? [String: Any])?.values.map({ $0 }) ?? [] {
            entries.append(space["Default"])
            if let display {
                entries.append((space["Displays"] as? [String: Any])?[display])
            }
        }

        var best: (date: Date, url: URL?)?
        for case let entry as [String: Any] in entries.compactMap({ $0 }) {
            guard let desktop = (entry["Desktop"] ?? entry["Linked"]) as? [String: Any] else { continue }
            let date = desktop["LastSet"] as? Date ?? .distantPast
            if best == nil || date > best!.date { best = (date, pictureURL(in: desktop)) }
        }
        return best?.url
    }

    nonisolated private static func pictureURL(in desktop: [String: Any]) -> URL? {
        guard
            let content = desktop["Content"] as? [String: Any],
            let choice = (content["Choices"] as? [[String: Any]])?.first,
            let configuration = choice["Configuration"] as? Data,
            let decoded = try? PropertyListSerialization.propertyList(from: configuration, format: nil) as? [String: Any]
        else { return nil }
        if let asset = decoded["assetID"] as? String {
            let video = aerials.appendingPathComponent("videos/\(asset).mov")
            if FileManager.default.fileExists(atPath: video.path) { return video }
            return aerials.appendingPathComponent("thumbnails/\(asset).png")
        }
        guard
            let relative = (decoded["url"] as? [String: Any])?["relative"] as? String,
            let url = URL(string: relative), url.isFileURL
        else { return nil }
        return url
    }

    nonisolated private static func displayUUID(_ displayID: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }
}
