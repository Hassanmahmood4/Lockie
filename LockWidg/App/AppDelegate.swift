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
            editOnScreen: { [weak self] layout in self?.editOnScreen(layout) }
        )
    )
    private lazy var screenEditor = ScreenEditorController(services: services)
    private lazy var lockScreen = LockScreenHost(services: services)
    private lazy var idleMonitor = IdleMonitor { [weak self] in self?.overlay.show() }
    private var shortcut: GlobalShortcut?
    private var registeredCombo: GlobalShortcut.Combo?
    private let logger = Logger(subsystem: "io.github.hassanmahmood4.lockwidg", category: "App")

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

        if !settings.hasLaunchedBefore {
            settings.hasLaunchedBefore = true
            settingsWindow.show(section: .general)
        }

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
        #endif
    }

    /// Opening LockWidg again, from Finder, Spotlight or the Dock, shows
    /// Settings. This is the way back when the menu bar icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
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
        let show = settings.showInDock
        guard show != appliedShowInDock else { return }
        let firstTime = appliedShowInDock == nil
        appliedShowInDock = show
        if firstTime && !show { return } // LSUIElement already keeps it out of the Dock.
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
