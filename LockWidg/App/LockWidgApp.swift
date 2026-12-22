import AppKit
import SwiftUI

@main
struct LockWidgApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra("LockWidg", systemImage: "clock") {
            MenuBarMenu(appDelegate: appDelegate)
        }
    }
}

private struct MenuBarMenu: View {
    let appDelegate: AppDelegate

    var body: some View {
        Button("Show LockWidg") { appDelegate.showOverlay() }
            .keyboardShortcut(GlobalShortcut.Combo.standard.swiftUIShortcut)

        Divider()

        Button("Quit LockWidg") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }
}
