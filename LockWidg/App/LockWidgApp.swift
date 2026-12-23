import AppKit
import SwiftUI

@main
struct LockWidgApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra("LockWidg", systemImage: "clock", isInserted: Binding(
            get: { appDelegate.settings.showMenuBarIcon },
            set: { appDelegate.settings.showMenuBarIcon = $0 }
        )) {
            MenuBarMenu(appDelegate: appDelegate)
        }
        .commands {
            // The app menu, shown while LockWidg is the active Dock app.
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { appDelegate.showSettings() }
                    .keyboardShortcut(",")
            }
            CommandGroup(after: .appSettings) {
                Button("Show LockWidg") { appDelegate.showOverlay() }
                    .keyboardShortcut(appDelegate.settings.shortcut.swiftUIShortcut)
            }
        }
    }
}

private struct MenuBarMenu: View {
    let appDelegate: AppDelegate

    var body: some View {
        Button("Show LockWidg") { appDelegate.showOverlay() }
            .keyboardShortcut(appDelegate.settings.shortcut.swiftUIShortcut)
        Button("Settings…") { appDelegate.showSettings() }
            .keyboardShortcut(",")

        switch appDelegate.spotify.authorization {
        case .granted:
            EmptyView()
        case .denied:
            Divider()
            Button("Open Automation Settings…") { SpotifyService.openAutomationSettings() }
        case .unknown:
            Divider()
            Button("Allow Spotify Access…") { appDelegate.requestSpotifyAccess() }
        }

        Divider()

        Button("Quit LockWidg Completely") { appDelegate.quitCompletely() }
            .keyboardShortcut("q")
    }
}
