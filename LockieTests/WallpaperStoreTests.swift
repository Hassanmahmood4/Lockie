import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import Lockie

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

struct DisplaySleepTests {
    @Test func readsBothTimes() {
        let output = """
        Battery Power:
         displaysleep         5
         sleep                1
        AC Power:
         sleep                1
         displaysleep         10
        """
        #expect(DisplaySleepSettings.parse(output) == .init(battery: 5, adapter: 10))
        #expect(DisplaySleepSettings.parse("AC Power:\n displaysleep 0") == .init(battery: nil, adapter: 0))
    }

    @Test func changesOnlyWhatDiffers() {
        #expect(DisplaySleepSettings.change(enabled: true, wanted: 2, system: 5, original: nil) == 2)
        #expect(DisplaySleepSettings.change(enabled: true, wanted: 2, system: 2, original: 5) == nil)
        #expect(DisplaySleepSettings.change(enabled: true, wanted: 2, system: nil, original: nil) == nil)
    }

    @Test func turningOffPutsTheOriginalBack() {
        #expect(DisplaySleepSettings.change(enabled: false, wanted: 0, system: 0, original: 10) == 10)
        // Changed in System Settings since: leave it alone.
        #expect(DisplaySleepSettings.change(enabled: false, wanted: 0, system: 20, original: 10) == nil)
        #expect(DisplaySleepSettings.change(enabled: false, wanted: 0, system: 0, original: nil) == nil)
    }

    @Test func scriptCompiles() {
        let script = NSAppleScript(source: DisplaySleepSettings.script(for: .init(battery: 2, adapter: 0)))
        var error: NSDictionary?
        #expect(script?.compileAndReturnError(&error) == true)
        #expect(error == nil)
    }

    @MainActor @Test func oldSingleTimeBecomesTheBatteryTime() throws {
        let name = "DisplaySleepTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(!AppSettings(defaults: defaults).turnsOffOnBattery)
        defaults.set(15, forKey: "lockScreenMinutes")
        let settings = AppSettings(defaults: defaults)
        #expect(settings.turnsOffOnBattery)
        #expect(settings.batteryMinutes == 15)
        settings.originalAdapterDisplaySleep = 10
        #expect(AppSettings(defaults: defaults).originalAdapterDisplaySleep == 10)
        settings.originalAdapterDisplaySleep = nil
        #expect(AppSettings(defaults: defaults).originalAdapterDisplaySleep == nil)
    }
}

struct DisplayHoldsTests {
    @Test func onlyOtherAppsKeepingTheDisplayOnCount() {
        let video: [String: Any] = ["AssertType": "PreventUserIdleDisplaySleep", "AssertLevel": 255]
        let music: [String: Any] = ["AssertType": "PreventUserIdleSystemSleep", "AssertLevel": 255]
        #expect(DisplayHolds.isHeld([7: [music, video]], except: 1))
        #expect(!DisplayHolds.isHeld([7: [music]], except: 1))
        #expect(!DisplayHolds.isHeld([1: [video]], except: 1))
    }

    @Test func lockCallExists() {
        #expect(ScreenLock.isAvailable)
    }
}

struct LockScreenWindowTests {
    @MainActor @Test func glassLooksActiveWithoutFocus() throws {
        let window = LockScreenWindow(screen: try #require(NSScreen.screens.first))
        let selector = NSSelectorFromString("_hasActiveAppearance")
        // Fails when macOS drops the method this relies on.
        #expect(NSWindow.instancesRespond(to: selector))
        #expect(window.value(forKey: "_hasActiveAppearance") as? Bool == true)
        #expect(!window.isKeyWindow)
    }
}

struct WallpaperCopiesLimitTests {
    /// Going back to an older picture must still find its copy.
    @Test func keepsMoreThanAFewPictures() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let context = try #require(CGContext(
            data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        let image = try #require(context.makeImage())
        let copies = WallpaperCopies(folder: folder)
        let pictures = (0..<10).map { URL(fileURLWithPath: "/gone/\($0).jpg") }
        for picture in pictures { copies.save(image, for: picture) }
        #expect(pictures.allSatisfy { FileManager.default.fileExists(atPath: copies.location(for: $0).path) })
    }
}
