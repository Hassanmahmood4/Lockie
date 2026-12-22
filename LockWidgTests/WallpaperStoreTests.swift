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
        let url = WallpaperStore.imageURL(index: data, display: display) { _ in true }
        #expect(url?.path == "/space-a-display.jpg")
    }

    @Test func skipsLiveWallpapersAndMissingFiles() throws {
        let data = try index([
            "SystemDefault": try entry("/exists.jpg", set: 10),
            "Displays": [display: try entry(nil, set: 50, provider: "com.example.LiveWallpaper")],
            "Spaces": ["A": ["Default": try entry("/deleted.jpg", set: 60)]],
        ])
        let url = WallpaperStore.imageURL(index: data, display: display) { $0.path == "/exists.jpg" }
        #expect(url?.path == "/exists.jpg")
    }

    @Test func unreadableIndexGivesNothing() {
        #expect(WallpaperStore.imageURL(index: Data("not a plist".utf8), display: display) { _ in true } == nil)
        #expect(WallpaperStore.imageURL(index: Data(), display: nil) { _ in true } == nil)
    }
}
