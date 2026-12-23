import CoreGraphics
import Foundation
import Testing
@testable import LockWidg

struct WallpaperStoreTests {
    private let display = "37D8832A-2D66-02CA-B9F7-8F30A301B230"

    private func entry(_ path: String?, set: TimeInterval, provider: String = "com.apple.wallpaper.choice.image") throws -> [String: Any] {
        var choice: [String: Any] = ["Provider": provider, "Files": []]
        if let path {
            let configuration: [String: Any] = ["type": "imageFile", "url": ["relative": URL(fileURLWithPath: path).absoluteString]]
            choice["Configuration"] = try PropertyListSerialization.data(fromPropertyList: configuration, format: .binary, options: 0)
        } else {
            choice["Configuration"] = Data("ambient".utf8)
        }
        return ["Desktop": ["Content": ["Choices": [choice]], "LastSet": Date(timeIntervalSince1970: set)]]
    }

    private func index(_ root: [String: Any]) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)
    }

    @Test func picksMostRecentlySetPictureForDisplay() throws {
        let data = try index([
            "AllSpacesAndDisplays": "$null",
            "SystemDefault": try entry("/old/default.jpg", set: 10),
            "Displays": [display: try entry("/display.jpg", set: 20)],
            "Spaces": [
                "A": ["Default": try entry("/space-a.jpg", set: 30), "Displays": [display: try entry("/space-a-display.jpg", set: 40)]],
                "B": ["Displays": ["OTHER": try entry("/other-display.jpg", set: 99)]],
            ],
        ])
        let url = WallpaperStore.imageURL(index: data, display: display)
        #expect(url?.path == "/space-a-display.jpg")
    }

    @Test func liveWallpaperDoesNotFallBackToAnOlderPicture() throws {
        let data = try index([
            "SystemDefault": try entry("/old.jpg", set: 10),
            "Displays": [display: try entry(nil, set: 50, provider: "com.example.LiveWallpaper")],
        ])
        #expect(WallpaperStore.imageURL(index: data, display: display) == nil)
    }

    @Test func aerialGivesItsStillPicture() throws {
        let configuration = try PropertyListSerialization.data(fromPropertyList: ["assetID": "ABC"], format: .binary, options: 0)
        let choice: [String: Any] = ["Provider": "com.apple.wallpaper.choice.aerials", "Configuration": configuration]
        let data = try index([
            "Displays": [display: ["Linked": ["Content": ["Choices": [choice]], "LastSet": Date(timeIntervalSince1970: 5)]]],
        ])
        #expect(WallpaperStore.imageURL(index: data, display: display)?.lastPathComponent == "ABC.png")
    }

    @Test func unreadableIndexGivesNothing() {
        #expect(WallpaperStore.imageURL(index: Data("not a plist".utf8), display: display) == nil)
        #expect(WallpaperStore.imageURL(index: Data(), display: nil) == nil)
    }
}

struct WallpaperCopiesTests {
    @Test func keepsOnlyTheNewestCopies() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let context = try #require(CGContext(
            data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        let image = try #require(context.makeImage())
        let copies = WallpaperCopies(folder: folder, limit: 2)
        let pictures = ["/a.jpg", "/b.jpg", "/c.jpg"].map { URL(fileURLWithPath: $0) }
        for (age, picture) in zip([30.0, 20.0, 0.0], pictures) {
            copies.save(image, for: picture)
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSinceNow: -age)],
                ofItemAtPath: copies.location(for: picture).path
            )
        }
        let exists = pictures.map { FileManager.default.fileExists(atPath: copies.location(for: $0).path) }
        #expect(exists == [false, true, true])

        // Using the older copy again keeps it when the next one is saved.
        copies.touch(pictures[1])
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -10)],
            ofItemAtPath: copies.location(for: pictures[2]).path
        )
        let new = URL(fileURLWithPath: "/d.jpg")
        copies.save(image, for: new)
        let left = (pictures + [new]).map { FileManager.default.fileExists(atPath: copies.location(for: $0).path) }
        #expect(left == [false, true, false, true])
    }
}

struct LockScreenTimerTests {
    @Test func idleTimeBeforeLockingDoesNotCount() {
        #expect(LockScreenTimer.remaining(limit: 300, sinceStart: 0, idle: 900) == 300)
        #expect(LockScreenTimer.remaining(limit: 300, sinceStart: 300, idle: 1200) == 0)
    }

    @Test func inputStartsTheTimeAgain() {
        #expect(LockScreenTimer.remaining(limit: 300, sinceStart: 290, idle: 10) == 290)
    }
}
