import AppKit
import OSLog

/// Keeps the display on for a chosen time on the lock screen, then turns it
/// off. Any key press, click or mouse movement starts the time again.
///
/// Like IdleMonitor, it sleeps until the earliest moment the time could be up
/// instead of polling. Nothing runs while the display is off.
@MainActor
final class LockScreenTimer {
    private var limit: TimeInterval = 0
    private var task: Task<Void, Never>?
    private var activity: (any NSObjectProtocol)?
    private var observers: [any NSObjectProtocol] = []
    private let logger = Logger(subsystem: "io.github.hassanmahmood4.lockwidg", category: "LockScreenTimer")

    /// Call when the Mac locks. 0 minutes leaves the display to macOS.
    func start(minutes: Int) {
        stop()
        guard minutes > 0 else { return }
        limit = TimeInterval(minutes * 60)
        let center = NSWorkspace.shared.notificationCenter
        observers = [
            center.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.release() }
            },
            center.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.hold() }
            },
        ]
        hold()
    }

    /// Call when the Mac unlocks.
    func stop() {
        release()
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observers = []
    }

    /// Seconds left. The Mac may already have been idle for a long time when
    /// it locks, so idle time from before the start does not count.
    nonisolated static func remaining(limit: TimeInterval, sinceStart: TimeInterval, idle: TimeInterval) -> TimeInterval {
        limit - min(sinceStart, idle)
    }

    private func hold() {
        release()
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.idleDisplaySleepDisabled],
            reason: "Keeping the lock screen on for the chosen time"
        )
        let start = ContinuousClock.now
        task = Task { [weak self, limit] in
            while !Task.isCancelled {
                let elapsed = (ContinuousClock.now - start) / .seconds(1)
                let left = Self.remaining(limit: limit, sinceStart: elapsed, idle: IdleMonitor.secondsIdle())
                if left <= 0 {
                    self?.turnDisplayOff()
                    return
                }
                try? await Task.sleep(for: .seconds(max(left, 1)), tolerance: .seconds(2))
            }
        }
    }

    private func release() {
        task?.cancel()
        task = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    private func turnDisplayOff() {
        release()
        // Needs no administrator rights, unlike changing pmset's settings.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["displaysleepnow"]
        do {
            try process.run()
        } catch {
            logger.error("Could not turn the display off: \(error.localizedDescription, privacy: .public)")
        }
    }
}
