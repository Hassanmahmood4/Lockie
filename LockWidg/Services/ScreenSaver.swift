import Foundation

/// Starts the macOS screen saver and tells when it starts and stops.
///
/// Undocumented: macOS has no public call for this, and the notifications are
/// not public either. If the call goes away, `isAvailable` is false and the
/// lock screen view simply stays until the display turns off.
@MainActor
final class ScreenSaver: NSObject {
    private typealias StartFunction = @convention(c) () -> Void

    private static let function: StartFunction? = {
        guard let library = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY),
              let symbol = dlsym(library, "SACScreenSaverStartNow")
        else { return nil }
        return unsafeBitCast(symbol, to: StartFunction.self)
    }()

    static var isAvailable: Bool { function != nil }

    static func start() { function?() }

    private let started: () -> Void
    private let stopped: () -> Void

    init(started: @escaping () -> Void, stopped: @escaping () -> Void) {
        self.started = started
        self.stopped = stopped
        super.init()
        // Like the lock notifications, these need immediate delivery.
        let center = DistributedNotificationCenter.default()
        center.addObserver(self, selector: #selector(didStart), name: .init("com.apple.screensaver.didstart"), object: nil, suspensionBehavior: .deliverImmediately)
        center.addObserver(self, selector: #selector(didStop), name: .init("com.apple.screensaver.didstop"), object: nil, suspensionBehavior: .deliverImmediately)
    }

    isolated deinit {
        DistributedNotificationCenter.default().removeObserver(self)
    }

    // Distributed notifications arrive on the main thread.
    @objc private func didStart() { started() }
    @objc private func didStop() { stopped() }
}
