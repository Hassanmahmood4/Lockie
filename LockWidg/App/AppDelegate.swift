import AppKit
import OSLog

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let settings = AppSettings()
    let spotify = SpotifyService()
    private let wallpaper = WallpaperService()
    private let battery = BatteryService()
    private lazy var weather = WeatherService(settings: settings)
    private lazy var ambientState = AmbientState(settings: settings)
    private lazy var services = AmbientServices(
        spotify: spotify,
        wallpaper: wallpaper,
        battery: battery,
        weather: weather,
        settings: settings,
        state: ambientState
    )
    private lazy var overlay = OverlayWindowController(services: services)
    private lazy var settingsWindow = SettingsWindowController(
        services: services,
        actions: SettingsActions(
            requestSpotifyAccess: { [weak self] in self?.requestSpotifyAccess() },
            editOnScreen: { [weak self] layout in self?.editOnScreen(layout) },
            quitCompletely: { [weak self] in self?.quitCompletely() }
        )
    )
    private lazy var screenEditor = ScreenEditorController(services: services)
    private lazy var lockScreen = LockScreenHost(services: services)
    private lazy var idleMonitor = IdleMonitor { [weak self] in self?.overlay.show() }
    private var shortcut: GlobalShortcut?
    private var registeredCombo: GlobalShortcut.Combo?
    private let logger = Logger(subsystem: "io.github.hassanmahmood4.lockwidg", category: "App")

    /// True when macOS started LockWidg at login, rather than the user.
    private var launchedAtLogin = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Only readable before launching finishes.
        let event = NSAppleEventManager.shared().currentAppleEvent
        launchedAtLogin = event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        applyDockSetting()
        shortcut = GlobalShortcut { [weak self] in
            guard let self, !self.screenEditor.isShown else { return }
            self.overlay.toggle()
        }
        registerShortcut()
        watchSettings()

        overlay.onVisibilityChange = { [weak self] shown in
            guard let self else { return }
            // Idle start only waits while the view is closed.
            if shown { idleMonitor.stop() } else { idleMonitor.start(minutes: settings.idleStartMinutes) }
        }
        idleMonitor.start(minutes: settings.idleStartMinutes)

        lockScreen.onLock = { [weak self] in
            // The editor would sit uselessly behind the lock screen.
            self?.screenEditor.hide()
        }
        lockScreen.start()
        wallpaper.start()

        if !settings.hasLaunchedBefore {
            settings.hasLaunchedBefore = true
            settingsWindow.show(section: .general)
        } else if settings.showInDock && !launchedAtLogin && !Self.opensDebugView {
            // Opened by the user, like any Dock app: show a window. Started
            // at login: stay quiet until the Mac locks or the shortcut is used.
            // SwiftUI closes windows opened while it is still setting up its
            // scenes at launch (seen on macOS 27.2), so wait a moment.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                self.settingsWindow.show()
            }
        }
        logger.info("Launched (at login: \(self.launchedAtLogin, privacy: .public))")

        #if DEBUG
        // For checking views during development: open the view at launch.
        if CommandLine.arguments.contains("--show-overlay") {
            overlay.show()
        }
        if CommandLine.arguments.contains("--show-settings") {
            settingsWindow.show()
        }
        if CommandLine.arguments.contains("--show-editor") {
            editOnScreen(.compact)
        }
        if CommandLine.arguments.contains("--show-editor-full") {
            editOnScreen(.full)
        }
        #endif
    }

    /// Opening LockWidg again, from Finder, Spotlight or the Dock, shows
    /// Settings. This is the way back when the menu bar icon is hidden.
    /// A development launch that opens a view itself, so Settings does not
    /// also open and pull macOS back to the desktop Space.
    private static var opensDebugView: Bool {
        #if DEBUG
        let flags = ["--show-overlay", "--show-settings", "--show-editor", "--show-editor-full"]
        return CommandLine.arguments.contains { flags.contains($0) }
        #else
        return false
        #endif
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if isInBackground {
            isInBackground = false
            applyDockSetting()
        }
        showSettings()
        return false
    }

    // MARK: Quitting

    /// True after Quit, while LockWidg keeps running with no windows and
    /// no Dock icon, so the lock screen view still works.
    private var isInBackground = false
    private var quitsForReal = false

    /// Quit (Cmd+Q, or Quit in the Dock) only sends LockWidg to the
    /// background. It really quits from "Quit LockWidg Completely", on log
    /// out, restart or shut down, or with Force Quit.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if quitsForReal || Self.systemIsEnding { return .terminateNow }
        moveToBackground()
        return .terminateCancel
    }

    func quitCompletely() {
        quitsForReal = true
        NSApplication.shared.terminate(nil)
    }

    private func moveToBackground() {
        isInBackground = true
        screenEditor.hide()
        overlay.hide()
        settingsWindow.close()
        NSApplication.shared.setActivationPolicy(.accessory)
        appliedShowInDock = false
        logger.info("Quit: moved to the background")
    }

    /// Log out, restart and shut down send the quit event with a reason.
    /// Holding those back would stop the Mac from shutting down.
    private static var systemIsEnding: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventID == kAEQuitApplication,
              let reason = event.attributeDescriptor(forKeyword: kAEQuitReason)
                ?? event.paramDescriptor(forKeyword: kAEQuitReason)
        else { return false }
        return reason.enumCodeValue != 0
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        let item = NSMenuItem(title: "Show LockWidg", action: #selector(showOverlayFromMenu), keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return menu
    }

    @objc private func showOverlayFromMenu() {
        showOverlay()
    }

    private var appliedShowInDock: Bool?

    private func applyDockSetting() {
        guard !isInBackground else { return }
        let show = settings.showInDock
        guard show != appliedShowInDock else { return }
        let firstTime = appliedShowInDock == nil
        appliedShowInDock = show
        if firstTime && show { return } // A normal app is already in the Dock.
        NSApplication.shared.setActivationPolicy(show ? .regular : .accessory)
        if !firstTime {
            // Changing the policy can send the app to the background; keep
            // Settings in front, since that is where the switch is.
            settingsWindow.show(section: .general)
        }
    }

    func showOverlay() {
        overlay.show()
    }

    func showSettings() {
        settingsWindow.show()
    }

    func editOnScreen(_ layout: PlayerLayout) {
        overlay.hide()
        screenEditor.show(layout: layout)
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

    // MARK: Settings changes

    private func registerShortcut() {
        let combo = settings.shortcut
        guard combo != registeredCombo else { return }
        if shortcut?.register(combo) == true {
            registeredCombo = combo
        } else {
            logger.error("Could not register the global shortcut \(combo.displayString, privacy: .public)")
            NSSound.beep()
            // Keep the last shortcut that worked.
            if let registeredCombo, registeredCombo != combo {
                shortcut?.register(registeredCombo)
                settings.shortcut = registeredCombo
            }
        }
    }

    private func watchSettings() {
        withObservationTracking {
            _ = settings.shortcut
            _ = settings.idleStartMinutes
            _ = settings.showOnLockScreen
            _ = settings.showInDock
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.applyDockSetting()
                if !self.settings.showOnLockScreen { self.lockScreen.remove() }
                self.registerShortcut()
                if !self.overlay.isShown {
                    self.idleMonitor.start(minutes: self.settings.idleStartMinutes)
                }
                self.watchSettings()
            }
        }
    }
}
