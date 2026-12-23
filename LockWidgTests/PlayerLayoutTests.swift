import Foundation
import Testing
@testable import LockWidg

struct AmbientLayoutTests {
    @Test func scaleUsesSmallerRatio() {
        #expect(AmbientLayout(size: CGSize(width: 1440, height: 900)).scale == 1)
        #expect(AmbientLayout(size: CGSize(width: 1728, height: 1117)).scale == 1.2)
        #expect(abs(AmbientLayout(size: CGSize(width: 2880, height: 1200)).scale - 4.0 / 3.0) < 1e-9)
    }

    @Test func compactPanelStaysAt534ForShortClocks() {
        #expect(AmbientLayout.compactPanelTop(clockBottom: 200) == 534)
    }

    @Test func compactPanelMovesDownForTallClocks() {
        #expect(AmbientLayout.compactPanelTop(clockBottom: 510) == 538)
    }

    @Test func compactPanelNeverGoesBelow550() {
        #expect(AmbientLayout.compactPanelTop(clockBottom: 900) == 550)
    }

    /// The system's lock screen message starts near 741.
    @Test func panelsEndAboveTheLockScreenMessage() {
        #expect(AmbientLayout.compactPanelMaxTop + AmbientLayout.compactPanelSize.height <= 736)
        #expect(AmbientLayout.fullPanelTop + AmbientLayout.fullPanelSize.height == 716)
        #expect(AmbientLayout.artworkBottom < AmbientLayout.fullPanelTop)
    }

    @Test func artworkIs380ForShortClocks() {
        #expect(AmbientLayout.artworkSide(clockBottom: 120) == 380)
    }

    @Test func artworkShrinksAsClockGrows() {
        #expect(AmbientLayout.artworkSide(clockBottom: 250) == 250)
    }

    @Test func artworkNeverBelow200() {
        #expect(AmbientLayout.artworkSide(clockBottom: 500) == 200)
    }
}

struct PlayerTimeTests {
    @Test func labelsAddUpToDuration() {
        let time = PlayerTime(position: 118.7, duration: 182)
        #expect(time.elapsed == "1:58")
        #expect(time.remaining == "-1:04")
    }

    @Test func clampsPastTheEnd() {
        let time = PlayerTime(position: 400, duration: 182)
        #expect(time.elapsed == "3:02")
        #expect(time.remaining == "-0:00")
    }

    @Test func showsHours() {
        #expect(PlayerTime.format(3725) == "1:02:05")
    }
}

@MainActor
struct AmbientStateTests {
    private func makeState(grace: Duration = .seconds(120)) -> AmbientState {
        let defaults = UserDefaults(suiteName: "AmbientStateTests-\(UUID().uuidString)")!
        return AmbientState(settings: AppSettings(defaults: defaults), pauseGrace: grace)
    }

    private func playback(_ state: SpotifyPlayerState, track: Bool = true) -> SpotifyPlayback {
        SpotifyPlayback(
            state: state,
            track: track ? SpotifyTrack(id: "1", name: "Song", artist: "", album: "", artworkURL: nil, duration: 100, rawDuration: 100_000) : nil,
            position: 0,
            positionDate: .now
        )
    }

    @Test func playingShowsPlayer() {
        let state = makeState()
        #expect(state.mode(for: playback(.playing), authorization: .granted) == .player(dimmed: false))
    }

    @Test func shortPauseDims() {
        let state = makeState()
        state.playbackStateChanged(.paused)
        #expect(state.mode(for: playback(.paused), authorization: .granted) == .player(dimmed: true))
    }

    @Test func longPauseShowsClock() async throws {
        let state = makeState(grace: .milliseconds(50))
        state.playbackStateChanged(.paused)
        try await Task.sleep(for: .milliseconds(3000))
        #expect(state.mode(for: playback(.paused), authorization: .granted) == .clock)
    }

    @Test func playingAgainCancelsPause() async throws {
        let state = makeState(grace: .milliseconds(50))
        state.playbackStateChanged(.paused)
        state.playbackStateChanged(.playing)
        try await Task.sleep(for: .milliseconds(3000))
        #expect(state.mode(for: playback(.playing), authorization: .granted) == .player(dimmed: false))
    }

    @Test func stoppedOrMissingShowsClock() {
        let state = makeState()
        #expect(state.mode(for: playback(.stopped), authorization: .granted) == .clock)
        #expect(state.mode(for: .notRunning, authorization: .granted) == .clock)
        #expect(state.mode(for: playback(.playing, track: false), authorization: .granted) == .clock)
    }

    @Test func noPermissionShowsClock() {
        let state = makeState()
        #expect(state.mode(for: playback(.playing), authorization: .unknown) == .clock)
        #expect(state.mode(for: playback(.playing), authorization: .denied) == .clock)
    }

    @Test func layoutIsRemembered() {
        let defaults = UserDefaults(suiteName: "AmbientStateTests-\(UUID().uuidString)")!
        let first = AmbientState(settings: AppSettings(defaults: defaults))
        first.playerLayout = .full
        let second = AmbientState(settings: AppSettings(defaults: defaults))
        #expect(second.playerLayout == .full)
    }
}
