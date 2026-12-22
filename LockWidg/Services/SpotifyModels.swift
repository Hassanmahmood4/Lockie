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

    static let notRunning = SpotifyPlayback(state: .notRunning, track: nil, position: 0, positionDate: .distantPast)

    /// The position moved forward locally between syncs.
    func position(at date: Date) -> TimeInterval {
        guard state == .playing else { return position }
        let moved = position + max(0, date.timeIntervalSince(positionDate))
        guard let duration = track?.duration, duration > 0 else { return moved }
        return min(moved, duration)
    }
}

/// One reading of Spotify's state, built from the status script's result list:
/// {player state, player position, name, artist, album, artwork url, duration, id}.
struct SpotifySnapshot: Equatable, Sendable {
    var state: SpotifyPlayerState
    var position: TimeInterval
    var track: SpotifyTrack?

    init(state: SpotifyPlayerState, position: TimeInterval, track: SpotifyTrack?) {
        self.state = state
        self.position = position
        self.track = track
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
}
