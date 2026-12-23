import AppKit
import Carbon
import ImageIO
import Observation
import OSLog
import SwiftUI

@MainActor
protocol SpotifyServicing: AnyObject, Observable {
    var playback: SpotifyPlayback { get }
    var authorization: SpotifyAuthorization { get }
    var artwork: NSImage? { get }
    /// A light colour taken from the artwork, for the clock in the full view.
    var artworkTint: Color? { get }
    /// The cover's dominant colour, for the progress bar, waveform and loop.
    var artworkAccent: Color? { get }
    /// Spotify's own volume, 0 to 1, which other devices change. It is
    /// separate from the Mac's. Nil when unknown.
    var volume: Double? { get }

    /// Call while a view shows Spotify. Listening and polling run only
    /// between the first begin and the last end.
    func beginObserving()
    func endObserving()

    func requestAuthorization() async
    func playPause() async
    func nextTrack() async
    func previousTrack() async
    /// Moves at once; Spotify follows.
    func seek(to seconds: TimeInterval)
    func setRepeating(_ on: Bool) async
    /// Puts Spotify's own volume at its highest, so the Mac's decides alone.
    func useFullVolume()
}

/// Controls the Spotify desktop app through Apple Events.
///
/// Uses the undocumented distributed notification
/// `com.spotify.client.PlaybackStateChanged` only as a hint to resync, so the
/// service still works, with polling alone, if Spotify stops sending it.
@MainActor
@Observable
final class SpotifyService: SpotifyServicing {
    nonisolated static let bundleIdentifier = "com.spotify.client"

    private(set) var playback = SpotifyPlayback.notRunning
    private(set) var authorization: SpotifyAuthorization
    private(set) var artwork: NSImage?
    private(set) var artworkTint: Color?
    private(set) var artworkAccent: Color?
    private(set) var volume: Double?

    @ObservationIgnored private let runner = AppleScriptRunner()
    @ObservationIgnored private let artworkCache = ArtworkCache()
    @ObservationIgnored private let logger = Logger(subsystem: "io.github.hassanmahmood4.lockwidg", category: "Spotify")

    @ObservationIgnored private var expectedSeek: ExpectedSeek?
    @ObservationIgnored private var observerCount = 0
    @ObservationIgnored private var changeReceiver: SpotifyChangeReceiver?
    @ObservationIgnored private var workspaceObservers: [any NSObjectProtocol] = []
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var isSyncing = false
    /// After play or pause is pressed, the state shown at once, kept until
    /// Spotify confirms it or a short time passes. Stops a sync that was
    /// already on its way from flipping the view back for a moment.
    @ObservationIgnored private var expectedState: (state: SpotifyPlayerState, until: Date)?
    /// The same, for the repeat switch.
    @ObservationIgnored private var expectedRepeat: (on: Bool, until: Date)?
    /// Set after `useFullVolume`, while Spotify may still report the old one.
    @ObservationIgnored private var fullVolumeUntil: Date?
    @ObservationIgnored private var needsResync = false
    @ObservationIgnored private var artworkURL: URL?
    @ObservationIgnored private let defaults: UserDefaults

    private static let grantedKey = "spotifyAccessGranted"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        authorization = defaults.bool(forKey: Self.grantedKey) ? .granted : .unknown
    }

    static var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty
    }

    // MARK: Observing

    func beginObserving() {
        observerCount += 1
        guard observerCount == 1 else { return }

        changeReceiver = SpotifyChangeReceiver { [weak self] in self?.scheduleSync() }

        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspaceObservers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == SpotifyService.bundleIdentifier else { return }
                MainActor.assumeIsolated { self?.scheduleSync() }
            })
        }

        pollTask = Task { [weak self] in
            var lastSync = ContinuousClock.now
            while !Task.isCancelled {
                let saving = PowerSource.prefersSaving
                let full: Duration = saving ? .seconds(10) : .seconds(5)
                let playing = self?.playback.state == .playing
                let interval: Duration = playing ? .seconds(saving ? 2 : 1) : full
                try? await Task.sleep(for: interval, tolerance: interval / 5)
                guard !Task.isCancelled else { return }
                if playing, ContinuousClock.now - lastSync < full {
                    await self?.checkPulse()
                } else {
                    await self?.sync()
                    lastSync = .now
                }
            }
        }

        scheduleSync()
    }

    func endObserving() {
        observerCount = max(0, observerCount - 1)
        guard observerCount == 0 else { return }

        changeReceiver = nil
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        workspaceObservers.removeAll()
        pollTask?.cancel()
        pollTask = nil
    }

    // MARK: Permission

    /// Sends Spotify one real request. The first time, macOS shows its
    /// permission dialog and the request waits for the answer.
    ///
    /// AEDeterminePermissionToAutomateTarget is not used: on macOS 27.2 it
    /// hung without ever reaching the privacy service.
    func requestAuthorization() async {
        guard Self.isRunning else { return }
        do {
            try await runner.run(Self.permissionScript)
            setAuthorization(.granted)
            await sync()
        } catch let error as AppleScriptError {
            handle(error)
        } catch {}
    }

    private func setAuthorization(_ value: SpotifyAuthorization) {
        if authorization != value { authorization = value }
        defaults.set(value == .granted, forKey: Self.grantedKey)
    }

    // MARK: Sync

    private func scheduleSync() {
        Task { await sync() }
    }

    /// Reads the full state. Overlapping requests collapse into one extra run.
    func sync() async {
        guard !isSyncing else {
            needsResync = true
            return
        }
        isSyncing = true
        defer { isSyncing = false }

        repeat {
            needsResync = false
            await syncOnce()
        } while needsResync
    }

    /// Spotify announces new songs, play and pause, but not dragging or volume
    /// changes, from this Mac or another device. This small script finds them.
    private func checkPulse() async {
        guard !isSyncing, canControl else { return }
        guard let pulse = try? await runner.run(Self.pulseScript, transform: SpotifyPulse.init(descriptor:)) else { return }
        applyVolume(pulse.volume)
        // A full reading, as the song may have changed too.
        if playback.state == .playing, playback.isOff(from: pulse.position, at: .now) { await sync() }
    }

    private func applyVolume(_ newVolume: Double?) {
        if let until = fullVolumeUntil {
            if Date.now <= until, let newVolume, newVolume < 0.99 { return }
            fullVolumeUntil = nil
        }
        if volume != newVolume { volume = newVolume }
    }

    private func syncOnce() async {
        guard Self.isRunning else {
            applyVolume(nil)
            apply(.notRunning)
            return
        }
        // Denied is still tried: it fails at once without a dialog, and
        // succeeds again if the user turns access back on in System Settings.
        guard authorization != .unknown else { return }
        do {
            let snapshot = try await runner.run(Self.statusScript, transform: SpotifySnapshot.init(descriptor:))
            // Spotify may have quit while the script ran.
            guard Self.isRunning else {
                apply(.notRunning)
                return
            }
            setAuthorization(.granted)
            applyVolume(snapshot.volume)
            apply(SpotifyPlayback(
                state: snapshot.state,
                track: snapshot.track,
                position: snapshot.position,
                positionDate: .now,
                repeating: snapshot.repeating
            ))
        } catch let error as AppleScriptError {
            handle(error)
        } catch {
            logger.error("Sync failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func apply(_ newPlayback: SpotifyPlayback) {
        var newPlayback = newPlayback
        if let expected = expectedState {
            if newPlayback.state == expected.state || Date.now > expected.until || newPlayback.state == .notRunning {
                expectedState = nil
            } else {
                // Spotify has not caught up yet: keep what the user pressed.
                newPlayback.state = playback.state
                newPlayback.position = playback.position
                newPlayback.positionDate = playback.positionDate
            }
        }
        if let expected = expectedSeek {
            if expected.isStale(newPlayback, comparedWith: playback) {
                // Read before Spotify moved: keep where the user dragged to.
                newPlayback.position = playback.position
                newPlayback.positionDate = playback.positionDate
            } else {
                expectedSeek = nil
            }
        }
        if let expected = expectedRepeat {
            if newPlayback.repeating == expected.on || Date.now > expected.until || newPlayback.state == .notRunning {
                expectedRepeat = nil
            } else {
                newPlayback.repeating = playback.repeating
            }
        }
        if playback != newPlayback { playback = newPlayback }
        loadArtwork(for: newPlayback.track?.artworkURL)
    }

    private func loadArtwork(for url: URL?) {
        guard url != artworkURL else { return }
        artworkURL = url
        guard let url else {
            artwork = nil
            artworkTint = nil
            artworkAccent = nil
            return
        }
        Task {
            let data = await artworkCache.data(for: url)
            let (tint, accent) = await Task.detached(priority: .utility) {
                (data.flatMap(ArtworkTint.tint(from:)), data.flatMap(ArtworkTint.accent(from:)))
            }.value
            // Ignore a late result if the track changed meanwhile.
            guard artworkURL == url else { return }
            // Set together, so artwork, background and clock tint crossfade as one.
            artwork = data.flatMap(NSImage.init(data:))
            artworkTint = tint.map { Color(red: $0.red, green: $0.green, blue: $0.blue) }
            artworkAccent = accent.map { Color(red: $0.red, green: $0.green, blue: $0.blue) }
        }
    }

    private func handle(_ error: AppleScriptError) {
        if error.isNotPermitted {
            setAuthorization(.denied)
        } else {
            logger.error("Script error \(error.code): \(error.message, privacy: .public)")
        }
    }

    // MARK: Controls

    func playPause() async {
        guard canControl else { return }
        // Show the change at once; the sync below corrects it if needed.
        var updated = playback
        updated.position = playback.position(at: .now)
        updated.positionDate = .now
        updated.state = playback.state == .playing ? .paused : .playing
        expectedState = (updated.state, .now + 2)
        playback = updated
        await command(Self.timed("tell application id \"com.spotify.client\" to playpause"))
    }

    func nextTrack() async {
        guard canControl else { return }
        await command(Self.timed("tell application id \"com.spotify.client\" to next track"))
    }

    func previousTrack() async {
        guard canControl else { return }
        await command(Self.timed("tell application id \"com.spotify.client\" to previous track"))
    }

    func seek(to seconds: TimeInterval) {
        guard canControl else { return }
        let target = max(0, min(seconds, playback.track?.duration ?? seconds))
        var updated = playback
        updated.position = target
        updated.positionDate = .now
        playback = updated
        let value = String(format: "%.2f", target)
        expectedSeek = ExpectedSeek(trackID: updated.track?.id, until: .now + 2)
        Task {
            await command(Self.timed("tell application id \"com.spotify.client\" to set player position to \(value)"), cache: false)
        }
    }

    func setRepeating(_ on: Bool) async {
        guard canControl else { return }
        expectedRepeat = (on, .now + 2)
        playback.repeating = on
        await command(Self.timed("tell application id \"com.spotify.client\" to set repeating to \(on)"))
    }

    func useFullVolume() {
        guard canControl, let current = volume, current < 0.99 else { return }
        volume = 1
        fullVolumeUntil = .now + 2
        Task {
            await command(Self.timed("tell application id \"com.spotify.client\" to set sound volume to 100"))
        }
    }

    private var canControl: Bool {
        Self.isRunning && authorization == .granted
    }

    private func command(_ source: String, cache: Bool = true) async {
        do {
            try await runner.run(source, cache: cache)
        } catch let error as AppleScriptError {
            handle(error)
        } catch {
            logger.error("Command failed: \(error.localizedDescription, privacy: .public)")
        }
        await sync()
    }

    /// No timeout: it waits while macOS shows its permission dialog.
    private static let permissionScript = """
    tell application id "com.spotify.client" to return (player state as string)
    """

    private static let pulseScript = timed("tell application id \"com.spotify.client\" to return {player position, sound volume}")

    /// Every field has its own `try`, so one missing value never hides the rest.
    /// The timeout keeps an unresponsive Spotify from blocking later scripts.
    private static let statusScript = """
    with timeout of 5 seconds
    tell application id "com.spotify.client"
        set playerState to ""
        set playerPosition to 0
        set trackName to ""
        set trackArtist to ""
        set trackAlbum to ""
        set trackArtwork to ""
        set trackDuration to 0
        set trackID to ""
        set isRepeating to false
        set soundVolume to -1
        try
            set soundVolume to sound volume
        end try
        try
            set isRepeating to repeating
        end try
        try
            set playerState to (player state as string)
        end try
        try
            set playerPosition to player position
        end try
        try
            set trackName to name of current track
        end try
        try
            set trackArtist to artist of current track
        end try
        try
            set trackAlbum to album of current track
        end try
        try
            set trackArtwork to artwork url of current track
        end try
        try
            set trackDuration to duration of current track
        end try
        try
            set trackID to id of current track
        end try
        return {playerState, playerPosition, trackName, trackArtist, trackAlbum, trackArtwork, trackDuration, trackID, isRepeating, soundVolume}
    end tell
    end timeout
    """

    private static func timed(_ source: String) -> String {
        "with timeout of 5 seconds\n\(source)\nend timeout"
    }

    static func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Receives Spotify's undocumented change notification.
///
/// macOS holds back ordinary distributed notifications for inactive apps, and
/// LockWidg is never the active app. Only the selector-based API can ask for
/// immediate delivery.
@MainActor
private final class SpotifyChangeReceiver: NSObject {
    private let changed: () -> Void

    init(changed: @escaping () -> Void) {
        self.changed = changed
        super.init()
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(playbackChanged),
            name: .init("com.spotify.client.PlaybackStateChanged"), object: nil, suspensionBehavior: .deliverImmediately
        )
    }

    isolated deinit {
        DistributedNotificationCenter.default().removeObserver(self)
    }

    // Distributed notifications arrive on the main thread.
    @objc private func playbackChanged() { changed() }
}

/// A seek Spotify may not have carried out yet.
struct ExpectedSeek {
    let trackID: String?
    let until: Date

    /// True if a reading still shows the position from before the seek.
    func isStale(_ reading: SpotifyPlayback, comparedWith shown: SpotifyPlayback, now: Date = .now) -> Bool {
        guard now <= until, reading.track?.id == trackID, reading.state == shown.state else { return false }
        return abs(reading.position(at: now) - shown.position(at: now)) > 2
    }
}

#if DEBUG
/// For previews and tests.
@MainActor
@Observable
final class FakeSpotifyService: SpotifyServicing {
    var playback: SpotifyPlayback
    var authorization: SpotifyAuthorization
    var artwork: NSImage?
    var artworkTint: Color? = Color(red: 0.85, green: 0.92, blue: 1.0)
    var artworkAccent: Color? = Color(red: 0.3, green: 0.6, blue: 1.0)
    var volume: Double? = 1

    init(
        playback: SpotifyPlayback = SpotifyPlayback(
            state: .playing,
            track: SpotifyTrack(
                id: "spotify:track:preview",
                name: "Preview Song",
                artist: "Preview Artist",
                album: "Preview Album",
                artworkURL: nil,
                duration: 215,
                rawDuration: 215_000
            ),
            position: 42,
            positionDate: .now
        ),
        authorization: SpotifyAuthorization = .granted
    ) {
        self.playback = playback
        self.authorization = authorization
    }

    func beginObserving() {}
    func endObserving() {}
    func requestAuthorization() async { authorization = .granted }
    func playPause() async {
        playback.position = playback.position(at: .now)
        playback.positionDate = .now
        playback.state = playback.state == .playing ? .paused : .playing
    }
    func nextTrack() async {}
    func previousTrack() async {}
    func seek(to seconds: TimeInterval) {
        playback.position = seconds
        playback.positionDate = .now
    }
    func setRepeating(_ on: Bool) async { playback.repeating = on }
    func useFullVolume() { volume = 1 }
}
#endif
