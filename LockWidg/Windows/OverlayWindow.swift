import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Shows AmbientView full screen on the main display of the unlocked Mac.
/// Everything is torn down on close, so nothing runs while hidden.
@MainActor
final class OverlayWindowController {
    private let services: AmbientServices
    private var window: OverlayWindow?
    private var keyMonitor: Any?
    private var screenObserver: (any NSObjectProtocol)?
    private var awakeActivity: (any NSObjectProtocol)?

    private let fadeDuration: TimeInterval = 0.3

    var isShown: Bool { window != nil }

    /// Called with true when the view opens and false when it closes.
    var onVisibilityChange: ((Bool) -> Void)?

    init(services: AmbientServices) {
        self.services = services
    }

    func toggle() {
        isShown ? hide() : show()
    }

    func show() {
        guard window == nil, let screen = NSScreen.screens.first else { return }

        let window = OverlayWindow(screen: screen)
        window.contentView = NSHostingView(rootView: AmbientView(services: services, context: .overlay))
        services.beginObserving()
        window.alphaValue = 0
        self.window = window

        window.makeKeyAndOrderFront(nil)
        NSCursor.setHiddenUntilMouseMoves(true)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = fadeDuration
            window.animator().alphaValue = 1
        }

        updateKeepAwake()
        watchPowerSource()
        onVisibilityChange?(true)

        // Escape closes. Only installed while the overlay is showing.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == UInt16(kVK_Escape) else { return event }
            MainActor.assumeIsolated { self?.hide() }
            return nil
        }

        // Follow the main display if the arrangement or resolution changes.
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.fitToMainScreen() }
        }
    }

    func hide() {
        guard let window else { return }
        self.window = nil
        services.endObserving()

        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        updateKeepAwake()
        onVisibilityChange?(false)

        NSAnimationContext.runAnimationGroup { context in
            context.duration = fadeDuration
            window.animator().alphaValue = 0
        }
        Task { [fadeDuration] in
            try? await Task.sleep(for: .seconds(fadeDuration))
            window.orderOut(nil)
            window.contentView = nil
        }
    }

    /// On mains power, keep the display awake while the view shows. On
    /// battery, macOS sleeps as usual.
    private func updateKeepAwake() {
        let wanted = isShown && !services.battery.isOnBattery
        if wanted, awakeActivity == nil {
            awakeActivity = ProcessInfo.processInfo.beginActivity(
                options: [.idleDisplaySleepDisabled],
                reason: "Showing LockWidg full screen on mains power"
            )
        } else if !wanted, let activity = awakeActivity {
            ProcessInfo.processInfo.endActivity(activity)
            awakeActivity = nil
        }
    }

    private func watchPowerSource() {
        withObservationTracking {
            _ = services.battery.isOnBattery
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.isShown else { return }
                self.updateKeepAwake()
                self.watchPowerSource()
            }
        }
    }

    private func fitToMainScreen() {
        guard let window, let screen = NSScreen.screens.first else { return }
        window.setFrame(screen.frame, display: true)
    }
}

/// A borderless window above the menu bar and Dock, on every Space.
///
/// A non-activating panel: it takes keyboard focus without bringing LockWidg
/// forward, so macOS never switches Spaces to reach the app's other windows,
/// and it can join another app's full-screen Space.
final class OverlayWindow: NSPanel {
    init(screen: NSScreen) {
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        isReleasedWhenClosed = false
        isOpaque = true
        backgroundColor = .black
        hasShadow = false
        isMovable = false
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
