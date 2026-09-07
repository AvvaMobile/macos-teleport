import Foundation
import os

/// Lightweight logging facade.
///
/// Logging is disabled by default and gated by a single atomic flag so that the
/// event tap callback — which runs on every mouse move — pays nothing more than
/// one relaxed load when the user has not opted in.
enum Log {

    private static let subsystem = Bundle.main.bundleIdentifier ?? "com.avvamobile.macos-teleport"

    private static let general = os.Logger(subsystem: subsystem, category: "general")
    private static let display = os.Logger(subsystem: subsystem, category: "display")
    private static let cursor = os.Logger(subsystem: subsystem, category: "cursor")

    /// Guarded by `flagLock`; read from the event tap thread and the main thread.
    nonisolated(unsafe) private static var isEnabled = false
    private static let flagLock = OSAllocatedUnfairLock()

    static var isDebugLoggingEnabled: Bool {
        flagLock.withLock { isEnabled }
    }

    static func setDebugLogging(_ enabled: Bool) {
        flagLock.withLock { isEnabled = enabled }
        if enabled {
            general.notice("Debug logging enabled")
        }
    }

    /// Always recorded: lifecycle and error conditions the user may need to
    /// diagnose a silent failure. Kept to a handful of events per session.
    static func important(_ message: String) {
        general.notice("\(message, privacy: .public)")
    }

    static func error(_ message: String) {
        general.error("\(message, privacy: .public)")
    }

    static func debugDisplay(_ message: @autoclosure () -> String) {
        guard isDebugLoggingEnabled else { return }
        let text = message()
        display.debug("\(text, privacy: .public)")
    }

    static func debugCursor(_ message: @autoclosure () -> String) {
        guard isDebugLoggingEnabled else { return }
        let text = message()
        cursor.debug("\(text, privacy: .public)")
    }
}
