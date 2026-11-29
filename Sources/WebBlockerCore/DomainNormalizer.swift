import Foundation

/// Turns user input (a domain or a full URL) into a domain that can be blocked.
///
/// Blocking works at the host name level, so paths, queries, ports and
/// credentials are discarded and a leading `www.` is removed (it is blocked
/// automatically together with the bare domain).
public enum DomainNormalizer {
    public enum Failure: Error, Equatable, LocalizedError, Sendable {
        case empty
        case invalid(String)
        case ipAddress(String)
        case reserved(String)
        case nonASCII(String)
        case tooLong

        public var errorDescription: String? {
            switch self {
            case .empty:
                return "Enter a domain or URL, for example youtube.com."
            case .invalid(let input):
                return "“\(input)” is not a valid domain. Enter something like youtube.com."
            case .ipAddress(let input):
                return "“\(input)” is an IP address. Only domain names can be blocked."
            case .reserved(let domain):
                return "“\(domain)” is a local name and cannot be blocked."
            case .nonASCII(let input):
                return "“\(input)” contains non-ASCII characters. Use its punycode form (xn--…)."
            case .tooLong:
                return "The domain is too long."
            }
        }
    }

    /// Top-level names that must never end up in /etc/hosts.
    static let reservedTopLevelNames: Set<String> = ["localhost", "local", "localdomain", "broadcasthost"]

    public static func normalize(_ input: String) throws -> String {
        let original = input.trimmingCharacters(in: .whitespacesAndNewlines)
        var text = original.lowercased()
        guard !text.isEmpty else { throw Failure.empty }

        // Drop the scheme ("https://").
        if let schemeRange = text.range(of: "://") {
            text = String(text[schemeRange.upperBound...])
        }
        // Drop path, query and fragment.
        if let cut = text.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" || $0 == "\\" }) {
            text = String(text[..<cut])
        }
        // Drop credentials ("user:password@host").
        if let at = text.lastIndex(of: "@") {
            text = String(text[text.index(after: at)...])
        }
        // Bracketed IPv6 literal, or several colons (bare IPv6 literal).
        if text.hasPrefix("[") || text.filter({ $0 == ":" }).count > 1 {
            throw Failure.ipAddress(original)
        }
        // Drop the port.
        if let colon = text.firstIndex(of: ":") {
            text = String(text[..<colon])
        }
        // Wildcards and stray dots.
        while text.hasPrefix("*.") { text.removeFirst(2) }
        while text.hasPrefix(".") { text.removeFirst() }
        while text.hasSuffix(".") { text.removeLast() }

        guard !text.isEmpty else { throw Failure.invalid(original) }
        guard text.unicodeScalars.allSatisfy(\.isASCII) else { throw Failure.nonASCII(original) }
        guard !isIPv4Address(text) else { throw Failure.ipAddress(original) }

        var labels = text.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard labels.count >= 2 else {
            if let only = labels.first, reservedTopLevelNames.contains(only) {
                throw Failure.reserved(only)
            }
            throw Failure.invalid(original)
        }
        guard labels.allSatisfy(isValidLabel) else { throw Failure.invalid(original) }

        let topLevel = labels[labels.count - 1]
        guard topLevel.contains(where: \.isLetter) else { throw Failure.invalid(original) }
        guard !reservedTopLevelNames.contains(topLevel) else { throw Failure.reserved(text) }

        // "www.example.com" -> "example.com" (www. is always blocked as well).
        if labels.count > 2, labels[0] == "www" {
            labels.removeFirst()
        }
        let domain = labels.joined(separator: ".")
        guard domain.count <= 253 else { throw Failure.tooLong }
        return domain
    }

    static func isValidLabel(_ label: String) -> Bool {
        guard (1...63).contains(label.count) else { return false }
        guard label.first != "-", label.last != "-" else { return false }
        return label.unicodeScalars.allSatisfy { scalar in
            ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) || scalar == "-"
        }
    }

    static func isIPv4Address(_ text: String) -> Bool {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        return parts.allSatisfy { part in
            !part.isEmpty && part.count <= 3 && part.allSatisfy(\.isNumber) && (Int(part) ?? 256) <= 255
        }
    }
}

/// Finds the block list entry that covers a host name.
public enum BlockMatcher {
    /// Returns the most specific domain in `domains` that equals `host` or is a
    /// parent domain of it.
    public static func matchingDomain(for host: String, in domains: [String]) -> String? {
        var normalizedHost = host.lowercased()
        while normalizedHost.hasSuffix(".") { normalizedHost.removeLast() }
        return domains
            .filter { normalizedHost == $0 || normalizedHost.hasSuffix("." + $0) }
            .max { $0.count < $1.count }
    }
}
