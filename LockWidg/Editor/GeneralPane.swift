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
                VStack(alignment: .leading, spacing: 8) {
                    Text("macOS shows its own large clock on the lock screen. Turn it off so the two clocks do not overlap: in System Settings, search for \"large clock\" and set Show large clock to Never.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button("Open System Settings") {
                        if let url = URL(string: "x-apple.systempreferences:") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            }

            Section {
                Toggle("Show in Dock", isOn: $settings.showInDock)
                Toggle("Show in menu bar", isOn: $settings.showMenuBarIcon)
            } header: {
                Text("App")
            } footer: {
                if !settings.showMenuBarIcon && !settings.showInDock {
                    Text("LockWidg keeps running. Use \(settings.shortcut.displayString) to show it, or open LockWidg again to return to Settings.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                HStack {
                    Text("Quit only sends LockWidg to the background, so the lock screen view keeps working. Open LockWidg again to come back here.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Quit LockWidg Completely", action: actions.quitCompletely)
                }
            } header: {
                Text("Quit")
            }

            Section("Start") {
                LoginItemToggle()
                Picker("Open after idle", selection: $settings.idleStartMinutes) {
                    ForEach(AppSettings.idleChoices, id: \.self) { minutes in
                        Text(Self.idleTitle(minutes)).tag(minutes)
                    }
                }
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
        default: "After \(minutes) minutes"
        }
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
