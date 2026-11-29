import Foundation

/// Renders and removes the block managed by WebBlocker inside /etc/hosts.
///
/// Everything outside the markers is preserved byte for byte.
public enum HostsFile {
    public static let beginMarker = "# >>> WebBlocker managed block (do not edit) >>>"
    public static let endMarker = "# <<< WebBlocker managed block <<<"

    /// Markers written when the app was called FocusBlocker, so its section is replaced too.
    static let legacyMarkers = (
        begin: "# >>> FocusBlocker managed block (do not edit) >>>",
        end: "# <<< FocusBlocker managed block <<<"
    )

    /// Subdomains that are blocked together with every domain.
    public static let implicitSubdomains = ["www", "m", "mobile"]

    /// Host names written for a domain, e.g. `youtube.com`, `www.youtube.com`, `m.youtube.com`…
    public static func hostnames(forDomain domain: String) -> [String] {
        [domain] + implicitSubdomains.map { "\($0).\(domain)" }
    }

    /// The managed section (markers included, newline terminated), or an empty
    /// string when there is nothing to block.
    public static func managedSection(domains: [String], ipv4: String, ipv6: String?) -> String {
        var seen = Set<String>()
        var hostnames: [String] = []
        for domain in domains {
            for hostname in self.hostnames(forDomain: domain) where seen.insert(hostname).inserted {
                hostnames.append(hostname)
            }
        }
        guard !hostnames.isEmpty else { return "" }

        var lines = [beginMarker]
        for hostname in hostnames {
            lines.append("\(ipv4)\t\(hostname)")
            if let ipv6 {
                lines.append("\(ipv6)\t\(hostname)")
            }
        }
        lines.append(endMarker)
        return lines.joined(separator: "\n") + "\n"
    }

    /// Removes the managed section from `content`.
    ///
    /// If the end marker is missing (someone edited the file by hand), only the
    /// begin marker and the lines after it that look like WebBlocker entries
    /// are removed.
    public static func removingManagedSection(from content: String, knownAddresses: Set<String> = defaultKnownAddresses) -> String {
        let current = removingSection(from: content, begin: beginMarker, end: endMarker, knownAddresses: knownAddresses)
        return removingSection(from: current, begin: legacyMarkers.begin, end: legacyMarkers.end, knownAddresses: knownAddresses)
    }

    private static func removingSection(from content: String, begin: String, end: String, knownAddresses: Set<String>) -> String {
        guard content.contains(begin) else { return content }
        let hasTrailingNewline = content.hasSuffix("\n")
        var lines = content.components(separatedBy: "\n")
        if hasTrailingNewline {
            lines.removeLast()
        }
        guard let beginIndex = lines.firstIndex(where: { isMarker($0, begin) }) else { return content }

        if let endIndex = lines[beginIndex...].firstIndex(where: { isMarker($0, end) }) {
            lines.removeSubrange(beginIndex...endIndex)
        } else {
            var index = beginIndex + 1
            while index < lines.count, looksManaged(lines[index], knownAddresses: knownAddresses) {
                index += 1
            }
            lines.removeSubrange(beginIndex..<index)
        }

        var result = lines.joined(separator: "\n")
        if hasTrailingNewline && !lines.isEmpty {
            result += "\n"
        }
        // Remove any further (duplicated) sections as well.
        return removingSection(from: result, begin: begin, end: end, knownAddresses: knownAddresses)
    }

    /// Returns `content` with the managed section replaced by one for `domains`
    /// (or removed if `domains` is empty). Idempotent.
    public static func applying(domains: [String], ipv4: String, ipv6: String?, to content: String) -> String {
        var result = removingManagedSection(from: content, knownAddresses: defaultKnownAddresses.union([ipv4] + (ipv6.map { [$0] } ?? [])))
        let section = managedSection(domains: domains, ipv4: ipv4, ipv6: ipv6)
        guard !section.isEmpty else { return result }
        if !result.isEmpty && !result.hasSuffix("\n") {
            result += "\n"
        }
        return result + section
    }

    /// Whether `content` already contains exactly the desired managed section.
    public static func isInSync(_ content: String, domains: [String], ipv4: String, ipv6: String?) -> Bool {
        applying(domains: domains, ipv4: ipv4, ipv6: ipv6, to: content) == content
    }

    public static let defaultKnownAddresses: Set<String> = [
        BlockNetwork.loopbackAliasIPv4, BlockNetwork.fallbackIPv4, BlockNetwork.ipv6, "0.0.0.0", "::",
    ]

    private static func isMarker(_ line: String, _ marker: String) -> Bool {
        line.trimmingCharacters(in: .whitespacesAndNewlines) == marker
    }

    private static func looksManaged(_ line: String, knownAddresses: Set<String>) -> Bool {
        let fields = line.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\r" })
        guard fields.count == 2 else { return line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let host = fields[1].lowercased()
        return knownAddresses.contains(String(fields[0])) && host != "localhost" && host != "broadcasthost"
    }
}
