import Foundation

/// The macOS setting "Start Screen Saver when inactive".
///
/// Undocumented: macOS keeps it as `idleTime`, in seconds, in the
/// `com.apple.screensaver` preferences of this user on this Mac. 0 is never.
enum ScreenSaverSettings {
    static let choices = [0, 1, 2, 3, 5, 10, 20, 30, 60]

    private static var domain: CFString { "com.apple.screensaver" as CFString }
    private static var key: CFString { "idleTime" as CFString }

    /// Nil when it was never changed, so macOS uses its own default.
    static var minutes: Int? {
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        let value = CFPreferencesCopyValue(key, domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        return (value as? NSNumber).map { $0.intValue / 60 }
    }

    /// True when an organisation's profile sets the time.
    static var isManaged: Bool {
        CFPreferencesAppValueIsForced(key, domain)
    }

    /// Returns false if macOS did not accept the change.
    static func setMinutes(_ minutes: Int) -> Bool {
        CFPreferencesSetValue(key, NSNumber(value: minutes * 60), domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        return CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
    }
}
