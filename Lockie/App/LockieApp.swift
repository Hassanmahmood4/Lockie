import AppKit
import SwiftUI

@main
struct LockieApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra("Lockie", image: "MenuBarIcon") {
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
        Button("Show Lockie") { appDelegate.showOverlay() }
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

        Button("Quit Lockie") { appDelegate.quitCompletely() }
            .keyboardShortcut("q")
    }
}
