import AppKit
import OSLog

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let spotify = SpotifyService()
    private lazy var overlay = OverlayWindowController(spotify: spotify)
    private var shortcut: GlobalShortcut?
    private let logger = Logger(subsystem: "io.github.hassanmahmood4.lockwidg", category: "App")

    func applicationDidFinishLaunching(_ notification: Notification) {
        let shortcut = GlobalShortcut { [weak self] in self?.overlay.toggle() }
        if !shortcut.register(.standard) {
            logger.error("Could not register the global shortcut \(GlobalShortcut.Combo.standard.displayString, privacy: .public)")
        }
        self.shortcut = shortcut

        Task { await spotify.checkAuthorization() }
    }

    func showOverlay() {
        overlay.show()
    }

    /// Shows macOS's permission dialog. Spotify must be running, or macOS
    /// cannot ask.
    func requestSpotifyAccess() {
        guard SpotifyService.isRunning else {
            let alert = NSAlert()
            alert.messageText = "Open Spotify First"
            alert.informativeText = "macOS can only ask for permission to control Spotify while it is running. Open Spotify, then try again."
            NSApplication.shared.activate()
            alert.runModal()
            return
        }
        NSApplication.shared.activate()
        Task { await spotify.requestAuthorization() }
    }
}
