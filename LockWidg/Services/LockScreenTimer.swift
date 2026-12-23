import AppKit
import OSLog

/// Decides how long the display stays on at the lock screen: on battery for a
/// chosen time, with the screen saver before it turns off if wanted, on the power adapter for as long as the Mac is locked. Any key
/// press, click or mouse movement starts the time again.
///
/// Like IdleMonitor, it sleeps until the earliest moment the time could be up
/// instead of polling. Nothing runs while the display is off.
@MainActor
final class LockScreenTimer {
    enum Mode: Equatable, Sendable {
        case leaveToMacOS
        case stayOn
        /// With a screen saver, the display turns off `after` it started.
        case turnOff(after: TimeInterval, saverAfter: TimeInterval? = nil)
    }

    enum Step: Equatable, Sendable {
        case wait(TimeInterval)
        case startScreenSaver
        case turnDisplayOff
    }

    /// Called when it is time for the screen saver.
    var onScreenSaver: (() -> Void)?

    private var mode = Mode.leaveToMacOS
    private var task: Task<Void, Never>?
    private var activity: (any NSObjectProtocol)?
    private var observers: [any NSObjectProtocol] = []
    private let logger = Logger(subsystem: "io.github.hassanmahmood4.lockwidg", category: "LockScreenTimer")

    /// Call when the Mac locks.
    func start(_ mode: Mode) {
        stop()
        self.mode = mode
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

    /// Call when the adapter is connected or disconnected while locked. The
    /// time starts again from that moment.
    func change(to mode: Mode) {
        guard mode != self.mode else { return }
        self.mode = mode
        // With the display off, waking it starts the time.
        if CGDisplayIsAsleep(CGMainDisplayID()) == 0 { hold() }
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

    /// What to do now. `saverStarted` is when the screen saver was started, in
    /// seconds since the start, or nil if it was not.
    nonisolated static func step(
        displayOff: TimeInterval, saver: TimeInterval?, saverStarted: TimeInterval?,
        sinceStart: TimeInterval, idle: TimeInterval
    ) -> Step {
        guard let saver else {
            let left = remaining(limit: displayOff, sinceStart: sinceStart, idle: idle)
            return left > 0 ? .wait(left) : .turnDisplayOff
        }
        // Input since the screen saver started has ended it. The second
        // leaves room for the two clocks being read at different moments.
        if let saverStarted, idle >= sinceStart - saverStarted - 1 {
            let left = displayOff - (sinceStart - saverStarted)
            return left > 0 ? .wait(left) : .turnDisplayOff
        }
        let left = remaining(limit: saver, sinceStart: sinceStart, idle: idle)
        return left > 0 ? .wait(left) : .startScreenSaver
    }

    /// Call when the screen saver ends while the Mac is still locked.
    func restart() {
        if CGDisplayIsAsleep(CGMainDisplayID()) == 0 { hold() }
    }

    private func hold() {
        release()
        guard mode != .leaveToMacOS else { return }
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.idleDisplaySleepDisabled],
            reason: "Keeping the lock screen on"
        )
        guard case .turnOff(let displayOff, let saver) = mode else { return }
        let start = ContinuousClock.now
        task = Task { [weak self] in
            var saverStarted: TimeInterval?
            while !Task.isCancelled {
                let elapsed = (ContinuousClock.now - start) / .seconds(1)
                switch Self.step(
                    displayOff: displayOff, saver: saver, saverStarted: saverStarted,
                    sinceStart: elapsed, idle: IdleMonitor.secondsIdle()
                ) {
                case .wait(let left):
                    try? await Task.sleep(for: .seconds(max(left, 1)), tolerance: .seconds(2))
                case .startScreenSaver:
                    saverStarted = elapsed
                    self?.onScreenSaver?()
                case .turnDisplayOff:
                    self?.turnDisplayOff()
                    return
                }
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
        logger.info("Turning the display off")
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
