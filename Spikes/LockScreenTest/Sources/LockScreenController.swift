import AppKit
@preconcurrency import SkyLightWindow
import SwiftUI

/// The only file that touches SkyLightWindow and the undocumented
/// com.apple.screenIsLocked / com.apple.screenIsUnlocked notifications.
@MainActor
@Observable
final class LockScreenController {
    enum WindowMode: String, CaseIterable, Identifiable {
        /// SkyLightOperator.delegateView, which makes its window key.
        case library
        /// Our own window that can never become key, passed to delegateWindow.
        case keyless

        var id: String { rawValue }
        var title: String {
            switch self {
            case .library: "Library Window (takes focus)"
            case .keyless: "Keyless Window (never takes focus)"
            }
        }
    }

    var windowMode: WindowMode = .library
    var imageEnabled = false
    var cutout: CutoutShape = .box
    var clearGlass = false

    // Shown inside the test view.
    private(set) var isLocked = false
    private(set) var shownAt: Date?
    private(set) var clicks = 0
    private(set) var spotifyStatus = "Not tried yet"
    private(set) var showsImage = false

    @ObservationIgnored private var controllers: [NSWindowController] = []
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var imageTimeout: Task<Void, Never>?
    @ObservationIgnored private var windowTimeout: Task<Void, Never>?

    /// The full-screen image removes itself after this long, so the password
    /// field can never stay hidden.
    private let imageLifetime: Duration = .seconds(30)

    /// The whole test view removes itself after this long, in case it blocks
    /// typing into the password field.
    private let windowLifetime: Duration = .seconds(90)

    init() {
        let center = DistributedNotificationCenter.default()
        observers.append(center.addObserver(
            forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screenLocked() }
        })
        observers.append(center.addObserver(
            forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screenUnlocked() }
        })
        EventLog.write("launched")
    }

    // MARK: Lock events

    private func screenLocked() {
        isLocked = true
        EventLog.write("screenIsLocked received")
        show(reason: "lock")
    }

    private func screenUnlocked() {
        isLocked = false
        EventLog.write("screenIsUnlocked received")
        remove(reason: "unlock")
    }

    // MARK: Windows

    func show(reason: String) {
        remove(reason: "replace")
        guard let screen = NSScreen.screens.first else {
            EventLog.write("show failed: no screen")
            return
        }

        clicks = 0
        shownAt = .now
        showsImage = imageEnabled
        scheduleImageTimeout()

        let view = AnyView(TestView(controller: self, screenSize: screen.frame.size))
        let controller: NSWindowController
        switch windowMode {
        case .library:
            controller = SkyLightOperator.shared.delegateView(view, toScreen: screen)
        case .keyless:
            let window = KeylessWindow(screen: screen)
            window.contentViewController = NSHostingController(rootView: view)
            window.setFrame(screen.frame, display: true)
            SkyLightOperator.shared.delegateWindow(window)
            window.orderFrontRegardless()
            controller = NSWindowController(window: window)
        }
        controller.window?.isReleasedWhenClosed = false
        controllers.append(controller)
        windowTimeout = Task { [weak self, windowLifetime] in
            try? await Task.sleep(for: windowLifetime)
            guard !Task.isCancelled else { return }
            self?.remove(reason: "timeout")
        }

        EventLog.write(
            "shown (reason: \(reason), mode: \(windowMode.rawValue), image: \(showsImage), "
                + "cut-out: \(cutout.rawValue), glass: \(clearGlass ? "clear" : "regular"), screen: \(Int(screen.frame.width))x\(Int(screen.frame.height)), "
                + "key: \(controller.window?.isKeyWindow ?? false))"
        )
    }

    func remove(reason: String) {
        imageTimeout?.cancel()
        imageTimeout = nil
        windowTimeout?.cancel()
        windowTimeout = nil
        guard !controllers.isEmpty else { return }
        for controller in controllers {
            controller.window?.orderOut(nil)
            controller.close()
        }
        controllers.removeAll()
        let visible = NSApplication.shared.windows.filter { $0.isVisible && $0 is KeylessWindow }.count
        EventLog.write("removed (reason: \(reason), keyless windows still visible: \(visible))")
    }

    func hideImage(reason: String) {
        guard showsImage else { return }
        showsImage = false
        imageTimeout?.cancel()
        EventLog.write("image hidden (reason: \(reason))")
    }

    private func scheduleImageTimeout() {
        imageTimeout?.cancel()
        guard showsImage else { return }
        imageTimeout = Task { [weak self, imageLifetime] in
            try? await Task.sleep(for: imageLifetime)
            guard !Task.isCancelled else { return }
            self?.hideImage(reason: "timeout")
        }
    }

    // MARK: Actions from the test view

    func registerClick() {
        clicks += 1
        EventLog.write("click test button pressed (count \(clicks), locked: \(isLocked))")
    }

    func playPause() async {
        spotifyStatus = "Sending..."
        EventLog.write("play/pause pressed (locked: \(isLocked))")
        let result = await SpotifyBridge.playPause()
        spotifyStatus = result
        EventLog.write("play/pause result: \(result)")
    }

    func requestSpotifyPermission() async {
        let result = await SpotifyBridge.playerState()
        EventLog.write("permission check result: \(result)")
    }
}

/// A lock screen window that never takes keyboard focus, so typing always
/// reaches the system password field.
private final class KeylessWindow: NSWindow {
    init(screen: NSScreen) {
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        collectionBehavior = [.fullScreenAuxiliary, .stationary, .canJoinAllSpaces, .ignoresCycle]
        canBecomeVisibleWithoutLogin = true
        level = NSWindow.Level(rawValue: Int(Int32.max - 2))
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
