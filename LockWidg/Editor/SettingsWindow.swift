import AppKit
import SwiftUI

/// Everything the settings window acts on.
@MainActor
struct SettingsActions {
    let requestSpotifyAccess: () -> Void
    let editOnScreen: (PlayerLayout) -> Void
}

@MainActor
final class SettingsWindowController {
    private var window: NSWindow?
    private let services: AmbientServices
    private let actions: SettingsActions

    init(services: AmbientServices, actions: SettingsActions) {
        self.services = services
        self.actions = actions
    }

    func show(section: SettingsSection = .smallPlayer) {
        if window == nil {
            let hosting = NSHostingController(rootView: SettingsView(services: services, actions: actions, initialSection: section))
            let window = NSWindow(contentViewController: hosting)
            window.title = "LockWidg Settings"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.toolbarStyle = .unified
            window.setContentSize(NSSize(width: 820, height: 600))
            window.contentMinSize = NSSize(width: 720, height: 520)
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApplication.shared.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func close() {
        window?.close()
    }

    private var tuckedAway = false

    /// Hides the window while a full-screen view shows. Otherwise macOS,
    /// when LockWidg activates, jumps to the Space that holds this window,
    /// pulling the user out of a full-screen app.
    func tuckAway() {
        guard let window, window.isVisible else { return }
        tuckedAway = true
        window.orderOut(nil)
    }

    /// Brings the window back, without taking focus, once the view closes.
    func bringBack() {
        guard tuckedAway else { return }
        tuckedAway = false
        window?.orderFront(nil)
    }
}

enum SettingsSection: String, CaseIterable, Identifiable, Hashable {
    case smallPlayer
    case bigView
    case general

    var id: String { rawValue }

    var title: String {
        switch self {
        case .smallPlayer: "Small Player"
        case .bigView: "Big View"
        case .general: "General"
        }
    }

    var symbol: String {
        switch self {
        case .smallPlayer: "rectangle.bottomhalf.inset.filled"
        case .bigView: "photo"
        case .general: "gearshape"
        }
    }
}

struct SettingsView: View {
    let services: AmbientServices
    let actions: SettingsActions
    @State var selection: SettingsSection?

    init(services: AmbientServices, actions: SettingsActions, initialSection: SettingsSection) {
        self.services = services
        self.actions = actions
        _selection = State(initialValue: initialSection)
    }

    var body: some View {
        NavigationSplitView {
            List(SettingsSection.allCases, selection: $selection) { section in
                Label(section.title, systemImage: section.symbol)
                    .tag(section)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 240)
        } detail: {
            switch selection ?? .smallPlayer {
            case .smallPlayer:
                ClockSettingsPane(layout: .compact, services: services, actions: actions)
                    .navigationTitle("Small Player")
            case .bigView:
                ClockSettingsPane(layout: .full, services: services, actions: actions)
                    .navigationTitle("Big View")
            case .general:
                GeneralPane(services: services, actions: actions)
                    .navigationTitle("General")
            }
        }
        .onAppear { services.beginObserving() }
        .onDisappear { services.endObserving() }
    }
}
