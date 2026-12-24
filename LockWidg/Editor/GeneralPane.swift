import ServiceManagement
import SwiftUI

struct GeneralPane: View {
    let services: AmbientServices
    let actions: SettingsActions

    var body: some View {
        @Bindable var settings = services.settings

        Form {
            Section("Lock Screen") {
                Toggle("Show on the lock screen", isOn: $settings.showOnLockScreen)
                DisplayTimeRows(settings: settings, hasBattery: services.battery.hasBattery)
                    .disabled(!settings.showOnLockScreen)
                VStack(alignment: .leading, spacing: 8) {
                    Text("macOS shows its own large clock on the lock screen. Turn it off so the two clocks do not overlap: in System Settings, search for \"large clock\" and set Show large clock to Never.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button("Open System Settings") {
                        SystemSettingsPage.main.open()
                    }
                }
            }

            LyricsSection(settings: settings) { actions.editOnScreen(.full) }

            Section("Screen Saver and Display") {
                Picker("Show LockWidg full screen", selection: $settings.idleStartMinutes) {
                    ForEach(AppSettings.idleChoices, id: \.self) { minutes in
                        Text(Self.idleTitle(minutes)).tag(minutes)
                    }
                }
                ScreenSaverPicker()
                HStack {
                    Text("When a password is needed after the display turns off is set in macOS.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Open Lock Screen Settings") { SystemSettingsPage.lockScreen.open() }
                }
            }

            Section("Wallpaper") {
                WallpaperRow(wallpaper: services.wallpaper)
            }

            Section("Start") {
                LoginItemToggle()
                LabeledContent("Shortcut") {
                    ShortcutRecorder(combo: $settings.shortcut)
                }
            }

            Section("Spotify") {
                SpotifyAccessRow(spotify: services.spotify, request: actions.requestSpotifyAccess)
            }

            Section {
                CitySearchField(weather: services.weather, location: $settings.weatherLocation)
                Picker("Temperature", selection: $settings.temperatureUnit) {
                    ForEach(TemperatureUnit.allCases) { unit in
                        Text(unit.title).tag(unit)
                    }
                }
            } header: {
                Text("Weather")
            } footer: {
                Link("Weather data by Open-Meteo.com", destination: URL(string: "https://open-meteo.com/")!)
                    .font(.footnote)
            }
        }
        .formStyle(.grouped)
        .onChange(of: settings.temperatureUnit) {
            Task { await services.weather.refreshIfNeeded() }
        }
        .onChange(of: settings.weatherLocation) {
            Task { await services.weather.refreshIfNeeded() }
        }
    }

    static func idleTitle(_ minutes: Int) -> String {
        switch minutes {
        case 0: "Never"
        case 1: "After 1 minute"
        case 60: "After 1 hour"
        default: "After \(minutes) minutes"
        }
    }
}

private struct LyricsSection: View {
    @Bindable var settings: AppSettings
    let editOnScreen: () -> Void

    var body: some View {
        Section {
            Toggle("Show lyrics in Big View", isOn: $settings.showLyrics)
            if settings.showLyrics {
                LabeledContent("Text size") {
                    Slider(value: $settings.lyrics.size, in: LyricsSettings.sizeRange) {
                        Text("Text size")
                    } minimumValueLabel: {
                        Image(systemName: "textformat.size.smaller")
                    } maximumValueLabel: {
                        Image(systemName: "textformat.size.larger")
                    }
                    .labelsHidden()
                }
                Picker("Lines", selection: $settings.lyrics.lineCount) {
                    ForEach(LyricsSettings.lineCounts, id: \.self) { Text("\($0)").tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Alignment", selection: $settings.lyrics.alignment) {
                    ForEach(LyricsAlignment.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Colour", selection: $settings.lyrics.color) {
                    ForEach(LyricsColor.allCases) { Text($0.title).tag($0) }
                }
                LabeledContent("Position") {
                    Button("Edit on Screen", action: editOnScreen)
                }
            }
        } header: {
            Text("Lyrics")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("To find lyrics, LockWidg sends each song's name, artist, album and length to LRCLIB. Songs without timed lyrics show none.")
                    .foregroundStyle(.secondary)
                Link("Lyrics from LRCLIB", destination: URL(string: "https://lrclib.net/")!)
            }
            .font(.footnote)
        }
    }
}

private enum SystemSettingsPage: String {
    case main = "x-apple.systempreferences:"
    case lockScreen = "x-apple.systempreferences:com.apple.Lock-Screen-Settings.extension"
    case screenRecording = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
    case wallpaper = "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension"

    @MainActor func open() {
        if let url = URL(string: rawValue) { NSWorkspace.shared.open(url) }
    }
}

/// How long the display stays on, on battery and on the power adapter. Also
/// changes the matching macOS settings, so System Settings shows the same.
private struct DisplayTimeRows: View {
    @Bindable var settings: AppSettings
    let hasBattery: Bool
    @State private var macOS: DisplaySleepSettings

    init(settings: AppSettings, hasBattery: Bool) {
        self.settings = settings
        self.hasBattery = hasBattery
        _macOS = State(initialValue: DisplaySleepSettings(settings: settings))
    }

    private var batteryChoices: [Int] {
        // Keep an earlier choice that is no longer in the list.
        Set(AppSettings.batteryChoices + [settings.batteryMinutes]).sorted()
    }

    var body: some View {
        Group {
            Picker("Turn on the lock screen", selection: $settings.lockAfterMinutes) {
                ForEach(AppSettings.lockAfterChoices, id: \.self) { minutes in
                    Text(minutes == 0 ? "Only when I lock the Mac" : GeneralPane.idleTitle(minutes)).tag(minutes)
                }
            }
            .disabled(!ScreenLock.isAvailable)
            if hasBattery {
                Toggle("On battery, turn the display off", isOn: $settings.turnsOffOnBattery)
                if settings.turnsOffOnBattery {
                    Picker("Time on the lock screen before it turns off", selection: $settings.batteryMinutes) {
                        ForEach(batteryChoices, id: \.self) { minutes in
                            Text(GeneralPane.idleTitle(minutes)).tag(minutes)
                        }
                    }
                }
            }
            Toggle("On power adapter, keep the display on", isOn: $settings.staysOnWithAdapter)
        }
        .disabled(macOS.isApplying)
        .onChange(of: settings.turnsOffOnBattery) { apply() }
        .onChange(of: settings.batteryMinutes) { apply() }
        .onChange(of: settings.staysOnWithAdapter) { apply() }
        .task { await macOS.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await macOS.refresh() }
        }

        if macOS.pending != DisplaySleepSettings.Times(), !macOS.isApplying {
            HStack {
                Text("System Settings still has a different display time. Changing it needs your Mac's password.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Update System Settings…") { apply() }
            }
        } else {
            Text("The lock screen turns on after this long without input, unless a video or call is on. The display options are also set in System Settings under Lock Screen, so macOS asks for your password when you change them.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func apply() {
        Task { await macOS.apply() }
    }
}

/// Changes the macOS setting itself, so it always matches System Settings.
private struct ScreenSaverPicker: View {
    @State private var minutes = ScreenSaverSettings.minutes
    @State private var failed = false

    private var choices: [Int] {
        // Keep a time chosen in System Settings that is not in the list.
        Set(ScreenSaverSettings.choices + [minutes].compactMap { $0 }).sorted()
    }

    var body: some View {
        Picker("Start the macOS screen saver", selection: Binding(
            get: { minutes },
            set: { newValue in
                guard let newValue else { return }
                failed = !ScreenSaverSettings.setMinutes(newValue)
                minutes = ScreenSaverSettings.minutes
            }
        )) {
            if minutes == nil {
                Text("macOS default").tag(Int?.none)
            }
            ForEach(choices, id: \.self) { choice in
                Text(GeneralPane.idleTitle(choice)).tag(Int?.some(choice))
            }
        }
        .disabled(ScreenSaverSettings.isManaged)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            minutes = ScreenSaverSettings.minutes
        }
        if failed {
            Text("macOS did not accept this change. Set it in Lock Screen settings instead.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

private struct WallpaperRow: View {
    let wallpaper: any WallpaperServicing
    @AppStorage("askedForScreenRecording") private var hasAsked = false

    var body: some View {
        LabeledContent("Current picture", value: wallpaper.imageURL?.lastPathComponent ?? "Not available")
        HStack {
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Open Wallpaper Settings") { SystemSettingsPage.wallpaper.open() }
        }
        if wallpaper.isFileUnavailable, wallpaper.image == nil {
            HStack {
                Text(WallpaperCapture.isAllowed
                    ? "LockWidg takes one picture of the wallpaper the next time you are on the desktop."
                    : "Or let LockWidg take one still picture of the wallpaper. macOS calls this Screen Recording. LockWidg captures only the wallpaper and never records. After allowing it, quit LockWidg completely and open it again.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                if !WallpaperCapture.isAllowed {
                    Button("Allow Wallpaper Capture…") {
                        // Asking also adds LockWidg to the list in System
                        // Settings, but macOS shows its message only once.
                        WallpaperCapture.requestPermission()
                        if hasAsked { SystemSettingsPage.screenRecording.open() }
                        hasAsked = true
                    }
                }
            }
        }
    }

    private var message: String {
        guard wallpaper.isFileUnavailable else {
            return "LockWidg follows your Mac's wallpaper."
        }
        return wallpaper.image == nil
            ? "The file for this picture was moved or deleted, or access to its folder is off, so LockWidg cannot show it. System Settings still lists deleted pictures. Add one from a file that is still on your Mac."
            : "The original file cannot be opened, so LockWidg is showing its saved picture."
    }
}

private struct LoginItemToggle: View {
    @State private var status = SMAppService.mainApp.status
    @State private var errorMessage: String?

    var body: some View {
        Toggle("Open at login", isOn: Binding(
            get: { status == .enabled || status == .requiresApproval },
            set: { setEnabled($0) }
        ))
        if status == .requiresApproval {
            HStack {
                Text("Approve LockWidg in System Settings under General, Login Items.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
            }
        }
        if let errorMessage {
            Text(errorMessage)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            errorMessage = nil
        } catch {
            errorMessage = "Could not change this setting: \(error.localizedDescription)"
        }
        status = SMAppService.mainApp.status
    }
}

private struct SpotifyAccessRow: View {
    let spotify: any SpotifyServicing
    let request: () -> Void

    var body: some View {
        switch spotify.authorization {
        case .granted:
            Label("LockWidg can show and control Spotify.", systemImage: "checkmark.circle.fill")
                .symbolRenderingMode(.multicolor)
        case .unknown:
            HStack {
                Text("Allow LockWidg to show your music and control playback. Until then, only the clock shows.")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Allow Spotify Access…", action: request)
            }
        case .denied:
            HStack {
                Text("Access to Spotify is turned off. Only the clock shows.")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Open Automation Settings…") { SpotifyService.openAutomationSettings() }
            }
        }
    }
}
