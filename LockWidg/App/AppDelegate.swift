import AppKit
import OSLog

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let overlay = OverlayWindowController()
    private var shortcut: GlobalShortcut?
    private let logger = Logger(subsystem: "io.github.hassanmahmood4.lockwidg", category: "App")

    func applicationDidFinishLaunching(_ notification: Notification) {
        let shortcut = GlobalShortcut { [weak self] in self?.overlay.toggle() }
        if !shortcut.register(.standard) {
            logger.error("Could not register the global shortcut \(GlobalShortcut.Combo.standard.displayString, privacy: .public)")
        }
        self.shortcut = shortcut
    }

    func showOverlay() {
        overlay.show()
    }
}
