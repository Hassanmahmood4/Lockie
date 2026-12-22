import Foundation
import Observation

enum AmbientMode: Equatable, Sendable {
    case player(dimmed: Bool)
    case clock
}

/// Shared by every view that shows AmbientView: which player layout is open,
/// and whether a pause has lasted long enough to switch to the clock.
@MainActor
@Observable
final class AmbientState {
    nonisolated static let pauseGrace: Duration = .seconds(120)

    var playerLayout: PlayerLayout {
        didSet { settings.lastPlayerLayout = playerLayout }
    }

    private(set) var pauseExpired = false

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var lastState: SpotifyPlayerState?
    @ObservationIgnored private var pauseTask: Task<Void, Never>?
    @ObservationIgnored private let pauseGrace: Duration

    init(settings: AppSettings, pauseGrace: Duration = AmbientState.pauseGrace) {
        self.settings = settings
        self.pauseGrace = pauseGrace
        playerLayout = settings.lastPlayerLayout
    }

    /// Call whenever Spotify's state may have changed. Repeated calls with the
    /// same state are ignored, so reopening a view does not restart the pause.
    func playbackStateChanged(_ state: SpotifyPlayerState) {
        guard state != lastState else { return }
        lastState = state
        pauseTask?.cancel()
        pauseTask = nil
        pauseExpired = false

        guard state == .paused else { return }
        pauseTask = Task { [weak self, pauseGrace] in
            try? await Task.sleep(for: pauseGrace, tolerance: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.pauseExpired = true
        }
    }

    func mode(for playback: SpotifyPlayback, authorization: SpotifyAuthorization) -> AmbientMode {
        guard authorization == .granted, playback.track != nil else { return .clock }
        switch playback.state {
        case .playing: return .player(dimmed: false)
        case .paused: return pauseExpired ? .clock : .player(dimmed: true)
        case .stopped, .notRunning: return .clock
        }
    }
}
