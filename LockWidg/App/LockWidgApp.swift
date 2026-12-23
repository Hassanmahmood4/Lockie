import AppKit
import SwiftUI

@main
struct LockWidgApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra("LockWidg", image: "MenuBarIcon") {
            MenuBarMenu(appDelegate: appDelegate)
        }
        .commands {
            // A menu bar app shows no app menu, but its shortcuts still work.
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { appDelegate.showSettings() }
                    .keyboardShortcut(",")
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

        Button("Quit LockWidg") { appDelegate.quitCompletely() }
            .keyboardShortcut("q")
    }
}
