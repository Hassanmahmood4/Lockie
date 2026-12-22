import Carbon
import Foundation

struct AppleScriptError: Error, Sendable {
    var code: Int
    var message: String

    /// The user said no in Privacy & Security > Automation.
    var isNotPermitted: Bool { code == Int(errAEEventNotPermitted) }
}

/// Runs AppleScript and Apple Event permission checks on one private serial
/// queue, so they never block the main thread or animation.
///
/// `@unchecked Sendable`: `compiled` is only touched on `queue`.
final class AppleScriptRunner: @unchecked Sendable {
    private let queue = DispatchQueue(label: "io.github.hassanmahmood4.lockwidg.applescript", qos: .userInitiated)
    private var compiled: [String: NSAppleScript] = [:]

    /// `cache` keeps the compiled script for reuse. Leave it off for scripts
    /// with values baked in, such as a seek position.
    func run<T: Sendable>(
        _ source: String,
        cache: Bool = true,
        transform: @escaping @Sendable (NSAppleEventDescriptor) -> T
    ) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                guard let script = self.script(for: source, cache: cache) else {
                    continuation.resume(throwing: AppleScriptError(code: -1, message: "Could not create script"))
                    return
                }
                var error: NSDictionary?
                let result = script.executeAndReturnError(&error)
                if let error {
                    continuation.resume(throwing: AppleScriptError(
                        code: error[NSAppleScript.errorNumber] as? Int ?? -1,
                        message: error[NSAppleScript.errorMessage] as? String ?? "Unknown error"
                    ))
                } else {
                    continuation.resume(returning: transform(result))
                }
            }
        }
    }

    func run(_ source: String, cache: Bool = true) async throws {
        _ = try await run(source, cache: cache) { _ in true }
    }

    private func script(for source: String, cache: Bool) -> NSAppleScript? {
        if let script = compiled[source] { return script }
        guard let script = NSAppleScript(source: source) else { return nil }
        var error: NSDictionary?
        script.compileAndReturnError(&error)
        if cache { compiled[source] = script }
        return script
    }
}
