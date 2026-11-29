import Foundation

/// Minimal parser for the request line and `Host` header of an HTTP/1.x request.
public struct HTTPRequestHead: Equatable, Sendable {
    public var method: String
    public var target: String
    /// Host name without port, lowercased.
    public var host: String?

    public init(method: String, target: String, host: String?) {
        self.method = method
        self.target = target
        self.host = host
    }

    private static let headerTerminator: [UInt8] = [13, 10, 13, 10] // \r\n\r\n

    /// Whether `bytes` contains the complete request head.
    public static func isComplete(_ bytes: [UInt8]) -> Bool {
        guard bytes.count >= headerTerminator.count else { return false }
        for start in 0...(bytes.count - headerTerminator.count)
        where bytes[start..<(start + headerTerminator.count)].elementsEqual(headerTerminator) {
            return true
        }
        return false
    }

    public static func parse(_ bytes: [UInt8]) -> HTTPRequestHead? {
        guard let text = String(bytes: bytes, encoding: .isoLatin1) else { return nil }
        let head = text.components(separatedBy: "\r\n\r\n").first ?? text
        let lines = head.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else { return nil }

        var host: String?
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            guard name == "host" else { continue }
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces).lowercased()
            host = stripPort(value)
            break
        }
        return HTTPRequestHead(method: String(parts[0]), target: String(parts[1]), host: host?.isEmpty == true ? nil : host)
    }

    static func stripPort(_ value: String) -> String {
        if value.hasPrefix("[") {
            // IPv6 literal: [::1]:8080
            if let close = value.firstIndex(of: "]") {
                return String(value[...close])
            }
            return value
        }
        if let colon = value.lastIndex(of: ":") {
            return String(value[..<colon])
        }
        return value
    }
}
