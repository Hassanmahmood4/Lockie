import Foundation
import Observation
import OSLog

/// The macOS settings "Turn display off on battery when inactive" and "Turn
/// display off on power adapter when inactive", in minutes. 0 is never.
///
/// Anyone may read them, but macOS only lets an administrator change them, so
/// a change shows the system's own password prompt. LockWidg never sees the
/// password.
@MainActor
@Observable
final class DisplaySleepSettings {
    struct Times: Equatable, Sendable {
        var battery: Int?
        var adapter: Int?
    }

    /// Nil until they have been read.
    private(set) var system: Times?
    /// True while the password prompt may be open.
    private(set) var isApplying = false

    @ObservationIgnored private let settings: AppSettings
    // Its own queue: the password prompt must not hold up Spotify's scripts.
    @ObservationIgnored private let runner = AppleScriptRunner()
    @ObservationIgnored private let logger = Logger(subsystem: "io.github.hassanmahmood4.lockwidg", category: "DisplaySleep")

    init(settings: AppSettings) {
        self.settings = settings
    }

    /// What macOS should be changed to. Nil parts are already right.
    var pending: Times {
        guard let system else { return Times() }
        return Times(
            battery: Self.change(
                enabled: settings.turnsOffOnBattery, wanted: settings.batteryMinutes,
                system: system.battery, original: settings.originalBatteryDisplaySleep
            ),
            adapter: Self.change(
                enabled: settings.staysOnWithAdapter, wanted: 0,
                system: system.adapter, original: settings.originalAdapterDisplaySleep
            )
        )
    }

    /// Turned on, macOS should have the wanted time. Turned off, it should get
    /// its original time back, unless someone changed it since.
    nonisolated static func change(enabled: Bool, wanted: Int, system: Int?, original: Int?) -> Int? {
        guard let system else { return nil }
        if enabled { return system == wanted ? nil : wanted }
        guard let original, system == wanted, original != wanted else { return nil }
        return original
    }

    func refresh() async {
        system = await Self.read()
    }

    /// Makes macOS match LockWidg. Asks for the password only when something
    /// has to change. If the user cancels, `pending` stays as it was.
    func apply() async {
        guard !isApplying else { return }
        isApplying = true
        defer { isApplying = false }
        await refresh()
        guard let system else { return }

        let change = pending
        if change != Times() {
            // Remember the times from before LockWidg changed them.
            if settings.turnsOffOnBattery, change.battery != nil, settings.originalBatteryDisplaySleep == nil {
                settings.originalBatteryDisplaySleep = system.battery
            }
            if settings.staysOnWithAdapter, change.adapter != nil, settings.originalAdapterDisplaySleep == nil {
                settings.originalAdapterDisplaySleep = system.adapter
            }
            do {
                try await runner.run(Self.script(for: change), cache: false)
            } catch {
                logger.error("macOS display times not changed: \(String(describing: error), privacy: .public)")
            }
            await refresh()
        }

        let left = pending
        if !settings.turnsOffOnBattery, left.battery == nil { settings.originalBatteryDisplaySleep = nil }
        if !settings.staysOnWithAdapter, left.adapter == nil { settings.originalAdapterDisplaySleep = nil }
    }

    nonisolated static func script(for change: Times) -> String {
        var commands: [String] = []
        if let battery = change.battery { commands.append("/usr/bin/pmset -b displaysleep \(battery)") }
        if let adapter = change.adapter { commands.append("/usr/bin/pmset -c displaysleep \(adapter)") }
        return """
        do shell script "\(commands.joined(separator: " && "))" \
        with prompt "LockWidg wants to change when macOS turns the display off." \
        with administrator privileges
        """
    }

    /// Reads the output of `pmset -g custom`.
    nonisolated static func parse(_ output: String) -> Times {
        var times = Times()
        var isBattery: Bool?
        for line in output.split(separator: "\n") {
            if line.hasPrefix("Battery Power") { isBattery = true; continue }
            if line.hasPrefix("AC Power") { isBattery = false; continue }
            if !line.hasPrefix(" ") { isBattery = nil; continue }
            let words = line.split(separator: " ")
            guard let isBattery, words.count >= 2, words[0] == "displaysleep", let minutes = Int(words[1]) else { continue }
            if isBattery { times.battery = minutes } else { times.adapter = minutes }
        }
        return times
    }

    @concurrent private nonisolated static func read() async -> Times? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-g", "custom"]
        let pipe = Pipe()
        process.standardOutput = pipe
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return parse(String(decoding: data, as: UTF8.self))
    }
}
