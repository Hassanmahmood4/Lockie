import Foundation
import Observation

enum PlayerLayout: String, Sendable {
    case compact
    case full
}

/// User preferences, saved in UserDefaults.
@MainActor
@Observable
final class AppSettings {
    @ObservationIgnored private let defaults: UserDefaults

    var lastPlayerLayout: PlayerLayout {
        didSet { defaults.set(lastPlayerLayout.rawValue, forKey: Keys.lastPlayerLayout) }
    }

    /// The compact player's clock. Also used when only the clock shows.
    var compactClock: ClockSettings {
        didSet { save(compactClock, key: Keys.compactClock) }
    }

    /// The full artwork view's clock.
    var fullClock: ClockSettings {
        didSet { save(fullClock, key: Keys.fullClock) }
    }

    /// Where the artwork and the player sit in the full artwork view.
    var bigViewPlacement: BigViewPlacement {
        didSet { save(bigViewPlacement, key: Keys.bigViewPlacement) }
    }

    /// Lyrics in the full artwork view. Off until the user turns them on, as
    /// finding them sends the song's name to LRCLIB.
    var showLyrics: Bool {
        didSet { defaults.set(showLyrics, forKey: Keys.showLyrics) }
    }

    var lyrics: LyricsSettings {
        didSet { save(lyrics, key: Keys.lyrics) }
    }

    /// Nil until the user picks a city. Weather stays hidden until then.
    var weatherLocation: WeatherLocation? {
        didSet {
            if let weatherLocation { save(weatherLocation, key: Keys.weatherLocation) }
            else { defaults.removeObject(forKey: Keys.weatherLocation) }
        }
    }

    var temperatureUnit: TemperatureUnit {
        didSet { defaults.set(temperatureUnit.rawValue, forKey: Keys.temperatureUnit) }
    }

    var showOnLockScreen: Bool {
        didSet { defaults.set(showOnLockScreen, forKey: Keys.showOnLockScreen) }
    }

    /// On battery, turn the display off after `batteryMinutes` on the lock
    /// screen. Off leaves it to macOS.
    var turnsOffOnBattery: Bool {
        didSet { defaults.set(turnsOffOnBattery, forKey: Keys.turnsOffOnBattery) }
    }

    var batteryMinutes: Int {
        didSet { defaults.set(batteryMinutes, forKey: Keys.batteryMinutes) }
    }

    /// On the power adapter, never turn the display off on the lock screen.
    var staysOnWithAdapter: Bool {
        didSet { defaults.set(staysOnWithAdapter, forKey: Keys.staysOnWithAdapter) }
    }

    /// Minutes without input before LockWidg locks the Mac, on battery and on
    /// the power adapter. 0 never locks by itself.
    var lockAfterMinutes: Int {
        didSet { defaults.set(lockAfterMinutes, forKey: Keys.lockAfterMinutes) }
    }

    /// The macOS display times from before LockWidg changed them, to put back
    /// when the options above are turned off. Nil when LockWidg changed nothing.
    var originalBatteryDisplaySleep: Int? {
        didSet { defaults.set(originalBatteryDisplaySleep, forKey: Keys.originalBatteryDisplaySleep) }
    }

    var originalAdapterDisplaySleep: Int? {
        didSet { defaults.set(originalAdapterDisplaySleep, forKey: Keys.originalAdapterDisplaySleep) }
    }

    /// Minutes without input before the view opens. 0 is off.
    var idleStartMinutes: Int {
        didSet { defaults.set(idleStartMinutes, forKey: Keys.idleStartMinutes) }
    }

    var shortcut: GlobalShortcut.Combo {
        didSet { save(shortcut, key: Keys.shortcut) }
    }

    /// Settings opens on the first launch so setup is easy to find.
    var hasLaunchedBefore: Bool {
        didSet { defaults.set(hasLaunchedBefore, forKey: Keys.hasLaunchedBefore) }
    }

    static let idleChoices = [0, 1, 2, 5, 10, 15, 30]
    /// The times System Settings offers too, so it can show them.
    static let batteryChoices = [1, 2, 3, 5, 10, 20, 30, 60]
    static let lockAfterChoices = [0, 1, 2, 3, 5, 10, 20, 30, 60]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        showOnLockScreen = defaults.object(forKey: Keys.showOnLockScreen) as? Bool ?? true
        // Before the battery and adapter options there was one time for both.
        let oldMinutes = defaults.integer(forKey: Keys.lockScreenMinutes)
        turnsOffOnBattery = defaults.object(forKey: Keys.turnsOffOnBattery) as? Bool ?? (oldMinutes > 0)
        batteryMinutes = defaults.object(forKey: Keys.batteryMinutes) as? Int ?? (oldMinutes > 0 ? oldMinutes : 2)
        staysOnWithAdapter = defaults.bool(forKey: Keys.staysOnWithAdapter)
        lockAfterMinutes = defaults.integer(forKey: Keys.lockAfterMinutes)
        originalBatteryDisplaySleep = defaults.object(forKey: Keys.originalBatteryDisplaySleep) as? Int
        originalAdapterDisplaySleep = defaults.object(forKey: Keys.originalAdapterDisplaySleep) as? Int
        idleStartMinutes = defaults.integer(forKey: Keys.idleStartMinutes)
        shortcut = Self.load(GlobalShortcut.Combo.self, key: Keys.shortcut, defaults: defaults) ?? .standard
        hasLaunchedBefore = defaults.bool(forKey: Keys.hasLaunchedBefore)
        weatherLocation = Self.load(WeatherLocation.self, key: Keys.weatherLocation, defaults: defaults)
        temperatureUnit = defaults.string(forKey: Keys.temperatureUnit).flatMap(TemperatureUnit.init)
            ?? (Locale.current.measurementSystem == .us ? .fahrenheit : .celsius)
        lastPlayerLayout = defaults.string(forKey: Keys.lastPlayerLayout).flatMap(PlayerLayout.init) ?? .compact
        compactClock = Self.load(ClockSettings.self, key: Keys.compactClock, defaults: defaults)?
            .clamped(for: .compact) ?? .compactDefault
        fullClock = Self.load(ClockSettings.self, key: Keys.fullClock, defaults: defaults)?
            .clamped(for: .full) ?? .fullDefault
        showLyrics = defaults.bool(forKey: Keys.showLyrics)
        lyrics = Self.load(LyricsSettings.self, key: Keys.lyrics, defaults: defaults)?.clamped() ?? LyricsSettings()
        bigViewPlacement = Self.load(BigViewPlacement.self, key: Keys.bigViewPlacement, defaults: defaults) ?? .standard
    }

    func clock(for layout: PlayerLayout) -> ClockSettings {
        layout == .compact ? compactClock : fullClock
    }

    func setClock(_ settings: ClockSettings, for layout: PlayerLayout) {
        let clamped = settings.clamped(for: layout)
        switch layout {
        case .compact: if compactClock != clamped { compactClock = clamped }
        case .full: if fullClock != clamped { fullClock = clamped }
        }
    }

    func resetClock(for layout: PlayerLayout) {
        setClock(.defaults(for: layout), for: layout)
    }

    /// The clock and, in the full artwork view, where things sit.
    func resetView(for layout: PlayerLayout) {
        resetClock(for: layout)
        if layout == .full, bigViewPlacement != .standard { bigViewPlacement = .standard }
    }

    func isViewStandard(for layout: PlayerLayout) -> Bool {
        clock(for: layout) == .defaults(for: layout) && (layout == .compact || bigViewPlacement == .standard)
    }

    private func save<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        }
    }

    private static func load<T: Decodable>(_ type: T.Type, key: String, defaults: UserDefaults) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    private enum Keys {
        static let lastPlayerLayout = "lastPlayerLayout"
        static let compactClock = "compactClock"
        static let fullClock = "fullClock"
        static let showLyrics = "showLyrics"
        static let lyrics = "lyrics"
        static let bigViewPlacement = "bigViewPlacement"
        static let weatherLocation = "weatherLocation"
        static let temperatureUnit = "temperatureUnit"
        static let showOnLockScreen = "showOnLockScreen"
        static let lockScreenMinutes = "lockScreenMinutes"
        static let turnsOffOnBattery = "turnsOffOnBattery"
        static let batteryMinutes = "batteryMinutes"
        static let staysOnWithAdapter = "staysOnWithAdapter"
        static let lockAfterMinutes = "lockAfterMinutes"
        static let originalBatteryDisplaySleep = "originalBatteryDisplaySleep"
        static let originalAdapterDisplaySleep = "originalAdapterDisplaySleep"
        static let idleStartMinutes = "idleStartMinutes"
        static let shortcut = "shortcut"
        static let hasLaunchedBefore = "hasLaunchedBefore"
    }
}
