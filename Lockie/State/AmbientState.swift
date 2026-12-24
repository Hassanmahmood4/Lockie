import Foundation
import Observation

enum AmbientMode: Equatable, Sendable {
    case player(dimmed: Bool)
    case clock
}

/// Shared by every view that shows AmbientView: which player layout is open,
/// and whether the player or only the clock shows.
@MainActor
@Observable
final class AmbientState {
    var playerLayout: PlayerLayout {
        didSet { settings.lastPlayerLayout = playerLayout }
    }

    @ObservationIgnored private let settings: AppSettings

    init(settings: AppSettings) {
        self.settings = settings
        playerLayout = settings.lastPlayerLayout
    }

    /// A paused song stays for as long as Spotify has it, as in macOS's own
    /// player.
    func mode(for playback: SpotifyPlayback, authorization: SpotifyAuthorization) -> AmbientMode {
        guard authorization == .granted, playback.track != nil else { return .clock }
        switch playback.state {
        case .playing: return .player(dimmed: false)
        case .paused: return .player(dimmed: true)
        case .stopped, .notRunning: return .clock
        }
    }
}
