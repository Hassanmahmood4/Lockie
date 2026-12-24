import CoreGraphics
import Foundation

/// Opens the view after a chosen time without keyboard or mouse input.
///
/// Instead of polling, it sleeps until the earliest moment the threshold could
/// be reached, checks once, and sleeps again for the remainder.
@MainActor
final class IdleMonitor {
    private let action: @MainActor () -> Void
    private var task: Task<Void, Never>?
    private var threshold: TimeInterval = 0

    init(action: @escaping @MainActor () -> Void) {
        self.action = action
    }

    /// 0 minutes turns it off.
    func start(minutes: Int) {
        stop()
        threshold = TimeInterval(minutes * 60)
        guard threshold > 0 else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let idle = Self.secondsIdle()
                if idle >= self.threshold {
                    self.action()
                    return
                }
                let wait = max(self.threshold - idle, 1)
                try? await Task.sleep(for: .seconds(wait), tolerance: .seconds(min(wait / 10, 10)))
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    static func secondsIdle() -> TimeInterval {
        // kCGAnyInputEventType
        guard let anyInput = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }
}
