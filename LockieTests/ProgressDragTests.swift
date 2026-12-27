import AppKit
import SwiftUI
import Testing
@testable import Lockie

/// Drags the progress bar with real mouse events, in a window without
/// keyboard focus, as on the lock screen.
@MainActor
struct ProgressDragTests {
    @Test func draggingTheBarSeeks() async throws {
        let spotify = FakeSpotifyService()
        let duration = try #require(spotify.playback.track?.duration)
        let window = NSWindow(contentRect: NSRect(x: -2000, y: -2000, width: 308, height: 40), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ProgressRow(spotify: spotify, scale: 1).frame(width: 308, height: 40))
        window.orderFrontRegardless()
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(200))
        #expect(!window.isKeyWindow)

        // The bar runs from 54 to 254, between the two time labels.
        // Pressed above the thin bar, inside the larger area that can be grabbed.
        try send(.leftMouseDown, x: 74, y: 33, to: window)
        try await Task.sleep(for: .milliseconds(50))
        for x in stride(from: 84.0, through: 204, by: 20) {
            try send(.leftMouseDragged, x: x, to: window)
            try await Task.sleep(for: .milliseconds(20))
        }
        try send(.leftMouseUp, x: 204, to: window)
        try await Task.sleep(for: .milliseconds(200))

        #expect(abs(spotify.playback.position / duration - 0.75) < 0.03)
    }

    @Test func draggingTheVolumeBarSetsTheVolume() async throws {
        let service = FakeVolumeService()
        let window = UnfocusedWindow(contentRect: NSRect(x: -2000, y: -2000, width: 308, height: 40), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: VolumeRow(service: service, spotify: FakeSpotifyService(), scale: 1).frame(width: 308, height: 40))
        window.orderFrontRegardless()
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(200))

        // Follows the mouse before it is let go.
        try send(.leftMouseDown, x: 104, to: window)
        #expect(service.volume == 0.25)
        try send(.leftMouseDragged, x: 154, to: window)
        #expect(service.volume == 0.5)
        try send(.leftMouseUp, x: 20, to: window)
        #expect(service.volume == 0)
    }

    /// The whole view, in a window that could take focus but never does, as
    /// on the lock screen. The first press must already count.
    @Test(arguments: [PlayerLayout.compact, .full], [SpotifyPlayerState.playing, .paused])
    func draggingSeeksInsideTheFullView(layout: PlayerLayout, playerState: SpotifyPlayerState) async throws {
        let spotify = FakeSpotifyService()
        spotify.playback.state = playerState
        let duration = try #require(spotify.playback.track?.duration)
        let settings = AppSettings(defaults: try #require(UserDefaults(suiteName: "ProgressDragTests")))
        settings.resetClock(for: layout)
        let services = AmbientServices(
            spotify: spotify, wallpaper: WallpaperService(), depth: FakeDepthService(), battery: FakeBatteryService(),
            weather: FakeWeatherService(), volume: FakeVolumeService(), lyrics: FakeLyricsService(), settings: settings, state: AmbientState(settings: settings)
        )
        services.state.playerLayout = layout
        let window = UnfocusedWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.setFrame(NSRect(x: -5000, y: -5000, width: 1440, height: 900), display: false)
        window.contentView = NSHostingView(rootView: AmbientView(services: services, context: .overlay))
        window.orderFrontRegardless()
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(900))

        // Distance from the top of the view to the middle of the bar.
        let clockBottom = ClockBlock.bottom(settings: settings.clock(for: layout), layout: layout, weather: services.weather, battery: services.battery)
        let compactTop = AmbientLayout.compactPanelTop(clockBottom: clockBottom)
        // Middle, top and bottom of the area that can be grabbed.
        let middle = layout == .compact ? compactTop + 90 : AmbientLayout.fullPanelTop + 70
        let candidates = [middle, middle - 10, middle + 10]
        for top in candidates {
            spotify.playback.position = 10
            let y = window.frame.height - top
            try send(.leftMouseDown, x: 660, y: y, to: window)
            try await Task.sleep(for: .milliseconds(50))
            for x in stride(from: 680.0, through: 760, by: 20) {
                try send(.leftMouseDragged, x: x, y: y, to: window)
                try await Task.sleep(for: .milliseconds(20))
            }
            try send(.leftMouseUp, x: 760, y: y, to: window)
            try await Task.sleep(for: .milliseconds(150))
            let fraction = spotify.playback.position / duration
            #expect(!window.isKeyWindow)
            #expect(fraction > 0.6 && fraction < 0.8, "top \(top) gave \(fraction)")
        }
    }

    private func send(_ type: NSEvent.EventType, x: CGFloat, y: CGFloat = 20, to window: NSWindow) throws {
        let event = try #require(NSEvent.mouseEvent(
            with: type, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ))
        window.sendEvent(event)
    }
}

private final class UnfocusedWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override func makeKey() {}
}

struct ExpectedSeekTests {
    private let now = Date(timeIntervalSince1970: 1000)

    private func playback(_ id: String, at position: TimeInterval) -> SpotifyPlayback {
        let track = SpotifyTrack(id: id, name: "", artist: "", album: "", artworkURL: nil, duration: 200, rawDuration: 200_000)
        return SpotifyPlayback(state: .playing, track: track, position: position, positionDate: now)
    }

    @Test func holdsTheNewSpotUntilSpotifyCatchesUp() {
        let seek = ExpectedSeek(trackID: "a", until: now + 2)
        let shown = playback("a", at: 150)
        #expect(seek.isStale(playback("a", at: 20), comparedWith: shown, now: now))
        #expect(!seek.isStale(playback("a", at: 150.5), comparedWith: shown, now: now))
        // A new song, or too long without an answer: trust Spotify.
        #expect(!seek.isStale(playback("b", at: 0), comparedWith: shown, now: now))
        #expect(!seek.isStale(playback("a", at: 20), comparedWith: shown, now: now + 3))
    }
}
