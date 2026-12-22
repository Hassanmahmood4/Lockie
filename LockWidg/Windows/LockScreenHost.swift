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
    private var observers: [any NSObjectProtocol] = []
    private let logger = Logger(subsystem: "io.github.hassanmahmood4.lockwidg", category: "LockScreen")

    /// Called when the Mac locks, before the window appears.
    var onLock: (() -> Void)?

    init(services: AmbientServices) {
        self.services = services
    }

    /// Starts listening for lock and unlock. Costs nothing until they happen.
    func start() {
        guard observers.isEmpty else { return }
        let center = DistributedNotificationCenter.default()
        observers.append(center.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screenLocked() }
        })
        observers.append(center.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screenUnlocked() }
        })
    }

    private func screenLocked() {
        onLock?()
        guard services.settings.showOnLockScreen else { return }
        show()
    }

    private func screenUnlocked() {
        remove()
    }

    private func show() {
        guard controller == nil, let screen = NSScreen.screens.first else { return }
        let view = AmbientView(services: services, context: .lockScreen)
            .frame(width: screen.frame.width, height: screen.frame.height)
        let controller = SkyLightOperator.shared.delegateView(AnyView(view), toScreen: screen)
        controller.window?.isReleasedWhenClosed = false
        self.controller = controller
        services.beginObserving()
        logger.info("Lock screen view shown")
    }

    /// Removes the window as soon as the Mac unlocks.
    func remove() {
        guard let controller else { return }
        self.controller = nil
        controller.window?.orderOut(nil)
        controller.close()
        services.endObserving()
        logger.info("Lock screen view removed")
    }
}
