import Foundation
import WebBlockerCore

/// Blocks outgoing QUIC (UDP port 443) with the macOS packet filter.
final class QUICFilter {
    private let tokenPath: String
    private let anchor: String
    private let log = WBLog(category: "quic-filter")
    private var lastFailure: String?

    /// The token lives in /var/run because pf forgets its references at reboot too.
    init(tokenPath: String = "/var/run/\(WebBlockerIdentifiers.daemonLabel).pf-token", anchor: String = PacketFilter.anchor) {
        self.tokenPath = tokenPath
        self.anchor = anchor
    }

    /// Makes sure the rule is loaded and pf is enabled. Returns an error message, or `nil` on success.
    func ensure() -> String? {
        do {
            if !PacketFilter.isLoaded(anchorOutput: try pfctl("-a", anchor, "-s", "rules").output) {
                let result = try pfctl("-a", anchor, "-f", "-", input: PacketFilter.rules)
                guard result.succeeded else { throw DaemonError("Could not load the pf rule: \(result.output)") }
                log.info("Blocking QUIC (UDP port 443).")
            }
            // Hold our own reference, so pf stays enabled if other software releases its own.
            let enabled = PacketFilter.isEnabled(infoOutput: try pfctl("-s", "info").output)
            if !enabled || storedToken() == nil {
                let result = try pfctl("-E")
                guard let token = PacketFilter.token(enableOutput: result.output) else {
                    throw DaemonError("Could not enable pf: \(result.output)")
                }
                try Data(token.utf8).write(to: URL(fileURLWithPath: tokenPath), options: .atomic)
            }
            guard PacketFilter.evaluatesAnchor(mainOutput: try pfctl("-s", "rules").output) else {
                throw DaemonError("The main pf ruleset does not evaluate com.apple/*, so QUIC is not blocked. Run: sudo pfctl -f /etc/pf.conf")
            }
            lastFailure = nil
            return nil
        } catch {
            let message = error.localizedDescription
            if message != lastFailure {
                lastFailure = message
                log.error(message)
            }
            return message
        }
    }

    /// Removes the rule and releases our reference, leaving pf as it was. Safe to call repeatedly.
    func disable() {
        _ = try? pfctl("-a", anchor, "-F", "rules")
        if let token = storedToken() {
            _ = try? pfctl("-X", token)
        }
        unlink(tokenPath)
        lastFailure = nil
    }

    private func storedToken() -> String? {
        guard let text = try? String(contentsOfFile: tokenPath, encoding: .utf8) else { return nil }
        return PacketFilter.isValidToken(text) ? text : nil
    }

    private func pfctl(_ arguments: String..., input: String? = nil) throws -> ProcessResult {
        try ProcessRunner.run("/sbin/pfctl", arguments, input: input.map { Data($0.utf8) })
    }
}
