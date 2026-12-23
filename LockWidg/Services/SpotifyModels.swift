import Foundation

enum SpotifyPlayerState: String, Sendable {
    case playing
    case paused
    case stopped
    case notRunning
}

enum SpotifyAuthorization: Sendable {
    /// The user has not allowed access through LockWidg yet. No scripts are
    /// sent on our own in this state, so macOS never shows its dialog
    /// unexpectedly, for example behind the full-screen view.
    case unknown
    case granted
    case denied
}

struct SpotifyTrack: Equatable, Sendable {
    var id: String
    var name: String
    var artist: String
    var album: String
    var artworkURL: URL?
    /// Seconds. Spotify reports milliseconds; see `rawDuration`.
    var duration: TimeInterval
    /// The value Spotify reported, kept to confirm its unit.
    var rawDuration: Double
}

struct SpotifyPlayback: Equatable, Sendable {
    var state: SpotifyPlayerState
    var track: SpotifyTrack?
    /// Seconds, as of `positionDate`.
    var position: TimeInterval
    var positionDate: Date
    /// Spotify's repeat setting. Scripts see only on or off.
    var repeating = false

    static let notRunning = SpotifyPlayback(state: .notRunning, track: nil, position: 0, positionDate: .distantPast)

    /// True when a reading does not fit the position moved forward locally,
    /// so someone dragged the song on this Mac or another device.
    func isOff(from reading: TimeInterval, at date: Date) -> Bool {
        abs(reading - position(at: date)) > 1
    }

    /// The position moved forward locally between syncs.
    func position(at date: Date) -> TimeInterval {
        guard state == .playing else { return position }
        let moved = position + max(0, date.timeIntervalSince(positionDate))
        guard let duration = track?.duration, duration > 0 else { return moved }
        return min(moved, duration)
    }
}

/// One reading of Spotify's state, built from the status script's result list:
/// {player state, player position, name, artist, album, artwork url, duration, id, repeating, sound volume}.
struct SpotifySnapshot: Equatable, Sendable {
    var state: SpotifyPlayerState
    var position: TimeInterval
    var track: SpotifyTrack?
    var repeating = false
    /// Spotify's own volume, 0 to 1. Nil when it was not reported.
    var volume: Double?

    init(state: SpotifyPlayerState, position: TimeInterval, track: SpotifyTrack?, repeating: Bool = false) {
        self.state = state
        self.position = position
        self.track = track
        self.repeating = repeating
    }

    /// Never fails: missing fields, for example while Spotify plays on another
    /// device, become empty values.
    init(descriptor: NSAppleEventDescriptor) {
        func string(_ index: Int) -> String {
            guard descriptor.numberOfItems >= index else { return "" }
            return descriptor.atIndex(index)?.stringValue ?? ""
        }
        func number(_ index: Int) -> Double {
            guard descriptor.numberOfItems >= index, let item = descriptor.atIndex(index) else { return 0 }
            let value = item.doubleValue
            return value.isFinite ? value : 0
        }

        state = SpotifyPlayerState(rawValue: string(1)) ?? .stopped
        position = max(0, number(2))
        repeating = descriptor.numberOfItems >= 9 && descriptor.atIndex(9)?.booleanValue == true

        volume = descriptor.numberOfItems >= 10 ? Self.volume(descriptor.atIndex(10)) : nil

        let name = string(3)
        let id = string(8)
        if name.isEmpty && id.isEmpty {
            track = nil
        } else {
            let rawDuration = number(7)
            track = SpotifyTrack(
                id: id,
                name: name,
                artist: string(4),
                album: string(5),
                artworkURL: URL(string: string(6)).flatMap { $0.scheme == "https" ? $0 : nil },
                duration: rawDuration / 1000,
                rawDuration: rawDuration
            )
        }
    }

    /// Spotify counts from 0 to 100; -1 stands for a missing value.
    static func volume(_ item: NSAppleEventDescriptor?) -> Double? {
        guard let value = item?.int32Value, value >= 0 else { return nil }
        return min(Double(value) / 100, 1)
    }
}

/// The light check between full readings: {player position, sound volume}.
struct SpotifyPulse: Equatable, Sendable {
    var position: TimeInterval
    var volume: Double?

    init?(descriptor: NSAppleEventDescriptor) {
        guard descriptor.numberOfItems >= 2, let first = descriptor.atIndex(1) else { return nil }
        let value = first.doubleValue
        guard value.isFinite, value >= 0 else { return nil }
        position = value
        volume = SpotifySnapshot.volume(descriptor.atIndex(2))
    }
}
