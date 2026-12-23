import AppKit
import OSLog
@preconcurrency import SkyLightWindow
import SwiftUI

/// Shows the view on the lock screen.
///
/// The only file that imports SkyLightWindow, which uses private system APIs,
/// and the only user of the undocumented com.apple.screenIsLocked and
/// com.apple.screenIsUnlocked notifications. If either stops working, the
/// window simply does not appear and the rest of the app carries on.
@MainActor
final class LockScreenHost {
    private let services: AmbientServices
    private var controller: NSWindowController?
    private let timer = LockScreenTimer()
    private var receiver: LockNotificationReceiver?
    private var screenSaver: ScreenSaver?
    /// True from locking until unlocking, also while the screen saver shows.
    private var isActive = false
    private var isSaverShowing = false
    private let logger = Logger(subsystem: "io.github.hassanmahmood4.lockwidg", category: "LockScreen")

    /// Called when the Mac locks, before the window appears.
    var onLock: (() -> Void)?

    /// Called when the Mac unlocks, after the window is gone.
    var onUnlock: (() -> Void)?

    init(services: AmbientServices) {
        self.services = services
    }

    /// Starts listening for lock and unlock. Costs nothing until they happen.
    func start() {
        guard receiver == nil else { return }
        receiver = LockNotificationReceiver(
            locked: { [weak self] in self?.screenLocked() },
            unlocked: { [weak self] in self?.screenUnlocked() }
        )
        screenSaver = ScreenSaver(
            started: { [weak self] in self?.saverStarted() },
            stopped: { [weak self] in self?.saverStopped() }
        )
        timer.onScreenSaver = { [weak self] in
            self?.logger.info("Starting the screen saver")
            ScreenSaver.start()
        }
    }

    private func screenLocked() {
        onLock?()
        guard services.settings.showOnLockScreen else { return }
        show()
    }

    private func screenUnlocked() {
        remove()
        onUnlock?()
    }

    private func show() {
        guard !isActive else { return }
        showWindow()
        guard controller != nil else { return }
        isActive = true
        timer.start(timerMode)
        watchPowerSource()
    }

    private func showWindow() {
        guard controller == nil, let screen = NSScreen.screens.first else { return }
        let view = AmbientView(services: services, context: .lockScreen)
            .frame(width: screen.frame.width, height: screen.frame.height)
        let controller = SkyLightOperator.shared.delegateView(AnyView(view), toScreen: screen)
        controller.window?.isReleasedWhenClosed = false
        self.controller = controller
        services.beginObserving()
        logger.info("Lock screen view shown")
    }

    /// The view sits above everything on the lock screen, so it has to go for
    /// the screen saver to be seen. That also stops all its work.
    private func saverStarted() {
        guard isActive, !isSaverShowing else { return }
        isSaverShowing = true
        closeWindow()
        logger.info("Screen saver started")
    }

    private func saverStopped() {
        guard isActive, isSaverShowing else { return }
        isSaverShowing = false
        logger.info("Screen saver stopped")
        showWindow()
        timer.restart()
    }

    private var timerMode: LockScreenTimer.Mode {
        let settings = services.settings
        if services.battery.isOnBattery {
            guard settings.turnsOffOnBattery else { return .leaveToMacOS }
            let saver = ScreenSaver.isAvailable ? settings.batterySaverMinutes : 0
            return .turnOff(
                after: TimeInterval(settings.batteryMinutes * 60),
                saverAfter: saver > 0 ? TimeInterval(saver * 60) : nil
            )
        }
        return settings.staysOnWithAdapter ? .stayOn : .leaveToMacOS
    }

    private func watchPowerSource() {
        withObservationTracking {
            _ = services.battery.isOnBattery
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.isActive else { return }
                self.timer.change(to: self.timerMode)
                self.watchPowerSource()
            }
        }
    }

    /// Removes the window as soon as the Mac unlocks.
    func remove() {
        guard isActive else { return }
        isActive = false
        isSaverShowing = false
        timer.stop()
        closeWindow()
    }

    private func closeWindow() {
        guard let controller else { return }
        self.controller = nil
        controller.window?.orderOut(nil)
        controller.close()
        services.endObserving()
        logger.info("Lock screen view removed")
    }
}

/// Receives the lock and unlock notifications.
///
/// LockWidg is a menu bar app, so it is never the active app, and macOS holds
/// back ordinary distributed notifications for inactive apps. Only the
/// selector-based API can ask for immediate delivery.
@MainActor
private final class LockNotificationReceiver: NSObject {
    private let locked: () -> Void
    private let unlocked: () -> Void

    init(locked: @escaping () -> Void, unlocked: @escaping () -> Void) {
        self.locked = locked
        self.unlocked = unlocked
        super.init()
        let center = DistributedNotificationCenter.default()
        center.addObserver(self, selector: #selector(screenLocked), name: .init("com.apple.screenIsLocked"), object: nil, suspensionBehavior: .deliverImmediately)
        center.addObserver(self, selector: #selector(screenUnlocked), name: .init("com.apple.screenIsUnlocked"), object: nil, suspensionBehavior: .deliverImmediately)
    }

    isolated deinit {
        DistributedNotificationCenter.default().removeObserver(self)
    }

    // Distributed notifications arrive on the main thread.
    @objc private func screenLocked() { locked() }
    @objc private func screenUnlocked() { unlocked() }
}
