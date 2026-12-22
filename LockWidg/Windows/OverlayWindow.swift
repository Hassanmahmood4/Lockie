import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Shows AmbientView full screen on the main display of the unlocked Mac.
/// Everything is torn down on close, so nothing runs while hidden.
@MainActor
final class OverlayWindowController {
    private let spotify: any SpotifyServicing
    private var window: OverlayWindow?
    private var keyMonitor: Any?
    private var screenObserver: (any NSObjectProtocol)?

    private let fadeDuration: TimeInterval = 0.3

    var isShown: Bool { window != nil }

    init(spotify: any SpotifyServicing) {
        self.spotify = spotify
    }

    func toggle() {
        isShown ? hide() : show()
    }

    func show() {
        guard window == nil, let screen = NSScreen.screens.first else { return }

        let window = OverlayWindow(screen: screen)
        window.contentView = NSHostingView(rootView: AmbientView(spotify: spotify))
        spotify.beginObserving()
        window.alphaValue = 0
        self.window = window

        NSApplication.shared.activate()
        window.makeKeyAndOrderFront(nil)
        NSCursor.setHiddenUntilMouseMoves(true)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = fadeDuration
            window.animator().alphaValue = 1
        }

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
        spotify.endObserving()

        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil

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

    private func fitToMainScreen() {
        guard let window, let screen = NSScreen.screens.first else { return }
        window.setFrame(screen.frame, display: true)
    }
}

/// A borderless window above the menu bar and Dock, on every Space.
final class OverlayWindow: NSWindow {
    init(screen: NSScreen) {
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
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
