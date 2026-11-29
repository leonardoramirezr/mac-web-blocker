import Foundation

/// The packet filter (pf) rule that blocks QUIC, and parsers for `pfctl` output.
///
/// Browsers may reuse a QUIC connection to one host for another one without any
/// name lookup: Google's servers announce `https://www.youtube.com` on the HTTP/3
/// connection of `www.google.com`, so Chromium never consults /etc/hosts for it.
/// Without QUIC, browsers fall back to TCP, which honors /etc/hosts.
public enum PacketFilter {
    /// The stock /etc/pf.conf evaluates `com.apple/*`, so no system file has to be edited.
    public static let anchor = "com.apple/250.WebBlocker"
    /// Reference to the anchors above in the main ruleset.
    static let parentAnchor = "anchor \"com.apple/*\""

    /// `return` makes connection attempts fail at once, so browsers fall back quickly.
    public static let rules = "block return out quick on ! lo0 proto udp from any to any port = 443\n"

    /// Whether the output of `pfctl -s info` says that pf is enabled.
    public static func isEnabled(infoOutput: String) -> Bool {
        infoOutput.split(whereSeparator: \.isNewline).contains { line in
            line.trimmingCharacters(in: .whitespaces).hasPrefix("Status: Enabled")
        }
    }

    /// Whether the output of `pfctl -a <anchor> -s rules` contains the QUIC rule and nothing that precedes it.
    public static func isLoaded(anchorOutput: String) -> Bool {
        meaningfulLines(anchorOutput).first == rules.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether the output of `pfctl -s rules` evaluates our anchor.
    public static func evaluatesAnchor(mainOutput: String) -> Bool {
        meaningfulLines(mainOutput).contains { $0.hasPrefix(parentAnchor) }
    }

    /// The enable reference printed by `pfctl -E` ("Token : 12345").
    public static func token(enableOutput: String) -> String? {
        for line in enableOutput.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2, parts[0] == "Token", isValidToken(parts[1]) {
                return parts[1]
            }
        }
        return nil
    }

    public static func isValidToken(_ text: String) -> Bool {
        !text.isEmpty && text.utf8.allSatisfy { (48...57).contains($0) }
    }

    /// Output lines without pfctl's notices about ALTQ and the `-f` option.
    private static func meaningfulLines(_ output: String) -> [String] {
        output.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { line in
                ["block ", "pass ", "anchor ", "scrub", "match "].contains { line.hasPrefix($0) }
            }
            .filter { !$0.hasPrefix("scrub") }
    }
}
