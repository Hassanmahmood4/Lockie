import AppKit

/// Appends test events to ~/Library/Logs/LockScreenTest.log so results can be
/// checked after unlocking. Never logs keystrokes.
@MainActor
enum EventLog {
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Logs/LockScreenTest.log")

    static func write(_ message: String) {
        let line = "\(Date.now.formatted(.iso8601)) \(message)\n"
        let data = Data(line.utf8)
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: url)
        }
    }

    static func reveal() {
        if !FileManager.default.fileExists(atPath: url.path) {
            write("log created")
        }
        NSWorkspace.shared.open(url)
    }
}
