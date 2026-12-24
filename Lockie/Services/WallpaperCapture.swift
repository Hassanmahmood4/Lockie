import AppKit
import ScreenCaptureKit

/// Takes one still picture of the desktop wallpaper, for wallpapers whose file
/// is gone. Never records, and captures only the wallpaper's own window, so
/// apps and desktop icons are never in the picture.
///
/// The window is undocumented: macOS 27.2 names it "Wallpaper", owned by
/// WindowManager, below the desktop icons. If that changes, this returns nil.
@MainActor
enum WallpaperCapture {
    /// Never asks the user.
    static var isAllowed: Bool { CGPreflightScreenCaptureAccess() }

    /// Shows macOS's permission dialog. macOS shows it only once.
    static func requestPermission() {
        _ = CGRequestScreenCaptureAccess()
    }

    static func capture(displayID: CGDirectDisplayID, scale: CGFloat) async -> CGImage? {
        guard isAllowed,
              let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        else { return nil }

        let display = CGDisplayBounds(displayID)
        let owners = ["com.apple.WindowManager", "com.apple.wallpaper.agent", "com.apple.dock"]
        guard let window = content.windows.first(where: { window in
            window.windowLayer < CGWindowLevelForKey(.desktopIconWindow)
                && window.title?.hasPrefix("Wallpaper") == true
                && owners.contains(window.owningApplication?.bundleIdentifier ?? "")
                && window.frame == display
        }) else { return nil }

        let configuration = SCStreamConfiguration()
        configuration.width = Int(display.width * scale)
        configuration.height = Int(display.height * scale)
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        return try? await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(desktopIndependentWindow: window),
            configuration: configuration
        )
    }
}
