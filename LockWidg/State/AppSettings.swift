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

    /// Minutes the display stays on at the lock screen. 0 leaves it to macOS.
    var lockScreenMinutes: Int {
        didSet { defaults.set(lockScreenMinutes, forKey: Keys.lockScreenMinutes) }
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

    /// On by default: LockWidg is a normal Dock app.
    var showInDock: Bool {
        didSet { defaults.set(showInDock, forKey: Keys.showInDock) }
    }

    /// Hiding the icon does not stop the app. Opening LockWidg again shows
    /// Settings, so there is always a way back.
    var showMenuBarIcon: Bool {
        didSet { defaults.set(showMenuBarIcon, forKey: Keys.showMenuBarIcon) }
    }

    static let idleChoices = [0, 1, 2, 5, 10, 15, 30]
    static let lockScreenChoices = [0, 1, 2, 5, 10, 15, 30, 60]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        showOnLockScreen = defaults.object(forKey: Keys.showOnLockScreen) as? Bool ?? true
        lockScreenMinutes = defaults.integer(forKey: Keys.lockScreenMinutes)
        idleStartMinutes = defaults.integer(forKey: Keys.idleStartMinutes)
        shortcut = Self.load(GlobalShortcut.Combo.self, key: Keys.shortcut, defaults: defaults) ?? .standard
        hasLaunchedBefore = defaults.bool(forKey: Keys.hasLaunchedBefore)
        showInDock = defaults.object(forKey: Keys.showInDock) as? Bool ?? true
        showMenuBarIcon = defaults.object(forKey: Keys.showMenuBarIcon) as? Bool ?? false
        weatherLocation = Self.load(WeatherLocation.self, key: Keys.weatherLocation, defaults: defaults)
        temperatureUnit = defaults.string(forKey: Keys.temperatureUnit).flatMap(TemperatureUnit.init)
            ?? (Locale.current.measurementSystem == .us ? .fahrenheit : .celsius)
        lastPlayerLayout = defaults.string(forKey: Keys.lastPlayerLayout).flatMap(PlayerLayout.init) ?? .compact
        compactClock = Self.load(ClockSettings.self, key: Keys.compactClock, defaults: defaults)?
            .clamped(for: .compact) ?? .compactDefault
        fullClock = Self.load(ClockSettings.self, key: Keys.fullClock, defaults: defaults)?
            .clamped(for: .full) ?? .fullDefault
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
        static let weatherLocation = "weatherLocation"
        static let temperatureUnit = "temperatureUnit"
        static let showOnLockScreen = "showOnLockScreen"
        static let lockScreenMinutes = "lockScreenMinutes"
        static let idleStartMinutes = "idleStartMinutes"
        static let shortcut = "shortcut"
        static let hasLaunchedBefore = "hasLaunchedBefore"
        static let showInDock = "showInDock"
        static let showMenuBarIcon = "showMenuBarIcon"
    }
}
