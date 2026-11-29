import Foundation

/// Requests understood by the daemon. Sent as one JSON line over a Unix socket.
public enum DaemonRequest: Codable, Sendable, Equatable {
    case status
    case events(after: Int)
    /// Always allowed.
    case addSite(input: String)
    /// Only allowed while editing is allowed (inside an edit window or when none are configured).
    case updateSite(id: UUID, input: String)
    /// Only allowed while editing is allowed.
    case removeSite(id: UUID)
    /// Always allowed.
    case activate
    /// Requires administrator authorization (an `AuthorizationExternalForm`).
    case deactivate(authorization: Data?)
    /// Allowed while editing is allowed, otherwise requires administrator authorization.
    case setEditWindows(windows: [EditWindow], authorization: Data?)
}

public struct RequestEnvelope: Codable, Sendable {
    public var protocolVersion: Int
    public var request: DaemonRequest

    public init(protocolVersion: Int = WebBlockerVersion.protocolVersion, request: DaemonRequest) {
        self.protocolVersion = protocolVersion
        self.request = request
    }
}

public enum DaemonResponse: Codable, Sendable, Equatable {
    case status(DaemonStatus)
    case events([BlockEvent])
    case failure(DaemonFailure)
}

/// An error reported by the daemon (or produced by the rules in `BlockerPolicy`).
public struct DaemonFailure: Error, Codable, Equatable, Sendable, LocalizedError, CustomStringConvertible {
    public enum Code: String, Codable, Sendable {
        case invalidInput
        case duplicate
        case notFound
        case limitReached
        case editingLocked
        case authorizationRequired
        case authorizationDenied
        case badRequest
        case unsupportedProtocol
        case internalError
    }

    public var code: Code
    public var message: String

    public init(_ code: Code, _ message: String) {
        self.code = code
        self.message = message
    }

    public var errorDescription: String? { message }
    public var description: String { "\(code.rawValue): \(message)" }
}

/// JSON configuration shared by both ends of the socket and by the state file.
public enum IPCCoding {
    public static func makeEncoder(pretty: Bool = false) -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = pretty ? [.prettyPrinted, .sortedKeys] : [.sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(fractionalISO8601))
        }
        return encoder
    }

    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            if let date = try? fractionalISO8601.parse(text) { return date }
            if let date = try? Date.ISO8601FormatStyle().parse(text) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid date: \(text)")
        }
        return decoder
    }

    private static let fractionalISO8601 = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
}
