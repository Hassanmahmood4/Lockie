import AppKit
import SwiftUI

@main
struct LockScreenTestApp: App {
    @State private var controller = LockScreenController()

    var body: some Scene {
        MenuBarExtra("Lock Screen Test", systemImage: "lock.display") {
            MenuContent(controller: controller)
        }
    }
}

private struct MenuContent: View {
    @Bindable var controller: LockScreenController

    var body: some View {
        Button("Show Test View Now") { controller.show(reason: "menu") }
        Button("Hide Test View") { controller.remove(reason: "menu") }

        Divider()

        Picker("Window Mode", selection: $controller.windowMode) {
            ForEach(LockScreenController.WindowMode.allCases) { mode in
                Text(mode.title).tag(mode)
            }
        }
        Toggle("Clear Glass (Less Blur)", isOn: $controller.clearGlass)
        Toggle("Full-Screen Image (Question 5)", isOn: $controller.imageEnabled)
        Picker("Cut-Out Shape", selection: $controller.cutout) {
            ForEach(CutoutShape.allCases) { shape in
                Text(shape.title).tag(shape)
            }
        }

        Divider()

        Button("Ask for Spotify Permission") {
            Task { await controller.requestSpotifyPermission() }
        }
        Button("Open Log") { EventLog.reveal() }

        Divider()

        Button("Quit") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }
}
