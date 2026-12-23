import AppKit
import IOKit.pwr_mgt
import OSLog

/// Locks the Mac after a chosen time without input, with the display still on,
/// so the lock screen view can be seen.
///
/// macOS may be set to turn the display off sooner, which would lock the Mac
/// with a black screen, so this holds the display on until it locks. Like
/// IdleMonitor, it sleeps until the time could be up instead of polling.
@MainActor
final class AutoLock {
    private var task: Task<Void, Never>?
    private var hold: (any NSObjectProtocol)?
    private let logger = Logger(subsystem: "io.github.hassanmahmood4.lockwidg", category: "AutoLock")

    /// 0 minutes turns it off. Call again after unlocking.
    func start(minutes: Int) {
        stop()
        guard minutes > 0, ScreenLock.isAvailable else { return }
        logger.info("Locking after \(minutes, privacy: .public) minutes without input")
        hold = ProcessInfo.processInfo.beginActivity(
            options: [.idleDisplaySleepDisabled],
            reason: "Keeping the display on until the lock screen shows"
        )
        let limit = TimeInterval(minutes * 60)
        let start = ContinuousClock.now
        task = Task { [weak self] in
            while !Task.isCancelled {
                // Counts from here, so changing the setting never locks at once.
                let elapsed = (ContinuousClock.now - start) / .seconds(1)
                let left = LockScreenTimer.remaining(limit: limit, sinceStart: elapsed, idle: IdleMonitor.secondsIdle())
                if left > 0 {
                    try? await Task.sleep(for: .seconds(max(left, 1)), tolerance: .seconds(2))
                } else if DisplayHolds.isHeldByAnotherApp {
                    // A film or a call is on. Look again in a minute.
                    self?.logger.info("Not locking: another app keeps the display on")
                    try? await Task.sleep(for: .seconds(60), tolerance: .seconds(10))
                } else {
                    self?.lock()
                    return
                }
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        if let hold { ProcessInfo.processInfo.endActivity(hold) }
        hold = nil
    }

    private func lock() {
        if ScreenLock.isUnlockedAndInFront {
            // Starts the macOS display time again. The Mac has been idle for
            // longer than that, so the display could go off while locking.
            var assertion: IOPMAssertionID = 0
            IOPMAssertionDeclareUserActivity("LockWidg shows the lock screen" as CFString, kIOPMUserActiveLocal, &assertion)
            let result = ScreenLock.lock()
            logger.info("Locked, result \(result, privacy: .public)")
        }
        stop()
    }
}

/// Whether another app, such as a video player, is keeping the display on.
enum DisplayHolds {
    static var isHeldByAnotherApp: Bool {
        var result: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&result) == kIOReturnSuccess,
              let holds = result?.takeRetainedValue() as? [NSNumber: [[String: Any]]]
        else { return false }
        return isHeld(holds, except: ProcessInfo.processInfo.processIdentifier)
    }

    static func isHeld(_ holds: [NSNumber: [[String: Any]]], except own: Int32) -> Bool {
        let types = ["PreventUserIdleDisplaySleep", "NoDisplaySleepAssertion"]
        return holds.contains { pid, assertions in
            pid.int32Value != own && assertions.contains {
                types.contains($0[kIOPMAssertionTypeKey] as? String ?? "")
                    && ($0[kIOPMAssertionLevelKey] as? Int ?? 0) != 0
            }
        }
    }
}

/// Locks the Mac at once, like Control-Command-Q.
///
/// Undocumented: macOS has no public call for this. If it ever goes away,
/// `isAvailable` is false and only the automatic lock stops working.
enum ScreenLock {
    private typealias LockFunction = @convention(c) () -> Int32

    private static let function: LockFunction? = {
        guard let library = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY),
              let symbol = dlsym(library, "SACLockScreenImmediate")
        else { return nil }
        return unsafeBitCast(symbol, to: LockFunction.self)
    }()

    static var isAvailable: Bool { function != nil }

    /// False when already locked, or when another user is using the Mac.
    static var isUnlockedAndInFront: Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return session["CGSSessionScreenIsLocked"] as? Bool != true
            && session[kCGSessionOnConsoleKey] as? Bool == true
    }

    static func lock() -> Int32 {
        function?() ?? -1
    }
}
