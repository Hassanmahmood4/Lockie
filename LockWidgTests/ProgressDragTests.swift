import AppKit
import SwiftUI
import Testing
@testable import LockWidg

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

    private func send(_ type: NSEvent.EventType, x: CGFloat, y: CGFloat = 20, to window: NSWindow) throws {
        let event = try #require(NSEvent.mouseEvent(
            with: type, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ))
        window.sendEvent(event)
    }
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
