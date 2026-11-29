import Foundation
import os

/// Logs to the unified log and, optionally, to standard error (the daemon's
/// standard error is redirected by launchd to /Library/Logs/WebBlocker/daemon.log).
public struct WBLog: Sendable {
    nonisolated(unsafe) public static var mirrorsToStandardError = false

    private let logger: Logger
    private let category: String

    public init(category: String) {
        self.category = category
        logger = Logger(subsystem: WebBlockerIdentifiers.logSubsystem, category: category)
    }

    public func info(_ message: String) {
        logger.info("\(message, privacy: .public)")
        mirror("INFO", message)
    }

    public func warning(_ message: String) {
        logger.warning("\(message, privacy: .public)")
        mirror("WARN", message)
    }

    public func error(_ message: String) {
        logger.error("\(message, privacy: .public)")
        mirror("ERROR", message)
    }

    private func mirror(_ level: String, _ message: String) {
        guard Self.mirrorsToStandardError else { return }
        let timestamp = Date().formatted(.iso8601)
        FileHandle.standardError.write(Data("\(timestamp) [\(level)] \(category): \(message)\n".utf8))
    }
}
