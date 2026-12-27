import AppKit
import OSLog

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let settings = AppSettings()
    let spotify = SpotifyService()
    private let wallpaper = WallpaperService()
    private let depth = DepthService()
    private let battery = BatteryService()
    private let volume = VolumeService()
    private let lyrics = LyricsService()
    private lazy var weather = WeatherService(settings: settings)
    private lazy var ambientState = AmbientState(settings: settings)
    private lazy var services = AmbientServices(
        spotify: spotify,
        wallpaper: wallpaper,
        depth: depth,
        battery: battery,
        weather: weather,
        volume: volume,
        lyrics: lyrics,
        settings: settings,
        state: ambientState
    )
    private lazy var overlay = OverlayWindowController(services: services)
    private lazy var settingsWindow = SettingsWindowController(
        services: services,
        actions: SettingsActions(
            requestSpotifyAccess: { [weak self] in self?.requestSpotifyAccess() },
            editOnScreen: { [weak self] layout in self?.editOnScreen(layout) }
        )
    )
    private lazy var screenEditor = ScreenEditorController(services: services)
    private lazy var lockScreen = LockScreenHost(services: services)
    private lazy var idleMonitor = IdleMonitor { [weak self] in self?.overlay.show() }
    private let autoLock = AutoLock()
    private var isLocked = false
    private var shortcut: GlobalShortcut?
    private var registeredCombo: GlobalShortcut.Combo?
    private let logger = Logger(subsystem: "io.github.hassanmahmood4.lockie", category: "App")

    /// True when macOS started Lockie at login, rather than the user.
    private var launchedAtLogin = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Only readable before launching finishes.
        let event = NSAppleEventManager.shared().currentAppleEvent
        launchedAtLogin = event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        shortcut = GlobalShortcut { [weak self] in
            guard let self, !self.screenEditor.isShown else { return }
            self.overlay.toggle()
        }
        registerShortcut()
        watchSettings()

        overlay.onVisibilityChange = { [weak self] shown in
            guard let self else { return }
            // Idle start only waits while the view is closed.
            if shown { idleMonitor.stop() } else { startIdleTimers() }
        }
        startIdleTimers()

        lockScreen.onLock = { [weak self] in
            // The editor would sit uselessly behind the lock screen.
            guard let self else { return }
            screenEditor.hide()
            isLocked = true
            idleMonitor.stop()
            autoLock.stop()
        }
        lockScreen.onUnlock = { [weak self] in
            self?.isLocked = false
            self?.startIdleTimers()
        }
        lockScreen.start()
        wallpaper.start()

        if !settings.hasLaunchedBefore {
            settings.hasLaunchedBefore = true
            settingsWindow.show(section: .general)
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

    /// Opening Lockie again, from Finder or Spotlight, shows Settings. This
    /// is the way back when the menu bar is too full to show the icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    // MARK: Quitting

    private var quitsForReal = false

    /// Cmd+Q in a window only closes Lockie's windows, so the lock screen
    /// view keeps working. It really quits from the menu bar icon, on log
    /// out, restart or shut down, or with Force Quit.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if quitsForReal || Self.systemIsEnding { return .terminateNow }
        screenEditor.hide()
        overlay.hide()
        settingsWindow.close()
        return .terminateCancel
    }

    func quitCompletely() {
        quitsForReal = true
        NSApplication.shared.terminate(nil)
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

    /// Waits for idle time while unlocked. Locked, neither has anything to do.
    private func startIdleTimers() {
        guard !isLocked else { return }
        if !overlay.isShown { idleMonitor.start(minutes: settings.idleStartMinutes) }
        autoLock.start(minutes: settings.showOnLockScreen ? settings.lockAfterMinutes : 0)
    }

    private func watchSettings() {
        withObservationTracking {
            _ = settings.shortcut
            _ = settings.idleStartMinutes
            _ = settings.showOnLockScreen
            _ = settings.lockAfterMinutes
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                if !self.settings.showOnLockScreen { self.lockScreen.remove() }
                self.registerShortcut()
                self.startIdleTimers()
                self.watchSettings()
            }
        }
    }
}
