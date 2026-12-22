import AppKit

/// Minimal Apple Events bridge for question 3. Scripts run on a private serial
/// queue so they never block the main thread.
enum SpotifyBridge {
    private static let bundleID = "com.spotify.client"
    private static let queue = DispatchQueue(label: "io.github.hassanmahmood4.lockscreentest.spotify")

    static var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    static func playPause() async -> String {
        await run("""
        tell application id "com.spotify.client"
            playpause
            delay 0.3
            return (player state as string)
        end tell
        """)
    }

    static func playerState() async -> String {
        await run("""
        tell application id "com.spotify.client" to return (player state as string)
        """)
    }

    /// Checks that Spotify is running first, so the script never launches it.
    private static func run(_ source: String) async -> String {
        guard isRunning else { return "Spotify is not running" }
        return await withCheckedContinuation { continuation in
            queue.async {
                var error: NSDictionary?
                let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
                if let error {
                    let number = error[NSAppleScript.errorNumber] as? Int ?? 0
                    let message = error[NSAppleScript.errorMessage] as? String ?? "unknown error"
                    continuation.resume(returning: "Error \(number): \(message)")
                } else {
                    continuation.resume(returning: result?.stringValue ?? "done")
                }
            }
        }
    }
}
