import Darwin
import Foundation

public enum DaemonClientError: Error, LocalizedError, Equatable, Sendable {
    case daemonUnavailable(String)
    case emptyResponse
    case unexpectedResponse
    case transport(String)

    public var errorDescription: String? {
        switch self {
        case .daemonUnavailable(let detail):
            return "The WebBlocker helper is not running (\(detail))."
        case .emptyResponse:
            return "The WebBlocker helper closed the connection without answering."
        case .unexpectedResponse:
            return "The WebBlocker helper sent an unexpected response."
        case .transport(let detail):
            return "Could not talk to the WebBlocker helper: \(detail)"
        }
    }
}

/// Synchronous client for the daemon's Unix socket. Call it off the main thread.
public final class DaemonClient: Sendable {
    /// Overrides the socket path, used for development against a non-root daemon.
    public static let socketEnvironmentKey = "WEBBLOCKER_SOCKET"

    public static var defaultSocketPath: String {
        ProcessInfo.processInfo.environment[socketEnvironmentKey] ?? WebBlockerPaths.socket
    }

    public let socketPath: String
    public let timeout: TimeInterval

    public init(socketPath: String = DaemonClient.defaultSocketPath, timeout: TimeInterval = 10) {
        self.socketPath = socketPath
        self.timeout = timeout
    }

    public func send(_ request: DaemonRequest) throws -> DaemonResponse {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw DaemonClientError.transport("socket() failed: \(String(cString: strerror(errno)))") }
        defer { close(fd) }
        SocketIO.configureStream(fd, timeout: timeout)

        do {
            try SocketIO.connectUnix(fd, path: socketPath)
        } catch let error as SocketError {
            if let code = error.errnoCode, code == ENOENT || code == ECONNREFUSED {
                throw DaemonClientError.daemonUnavailable(String(cString: strerror(code)))
            }
            throw DaemonClientError.transport(error.localizedDescription)
        }

        do {
            var payload = try IPCCoding.makeEncoder().encode(RequestEnvelope(request: request))
            payload.append(0x0A)
            try SocketIO.writeAll(fd, payload)
            shutdown(fd, SHUT_WR)
            let data = try SocketIO.readToEnd(fd, limit: 32 * 1024 * 1024)
            guard !data.isEmpty else { throw DaemonClientError.emptyResponse }
            return try IPCCoding.makeDecoder().decode(DaemonResponse.self, from: data)
        } catch let error as DaemonClientError {
            throw error
        } catch let error as DecodingError {
            throw DaemonClientError.transport("invalid response (\(error))")
        } catch {
            throw DaemonClientError.transport(error.localizedDescription)
        }
    }

    /// Sends a request that is answered with the daemon status. Daemon failures are thrown as `DaemonFailure`.
    @discardableResult
    public func perform(_ request: DaemonRequest) throws -> DaemonStatus {
        switch try send(request) {
        case .status(let status):
            return status
        case .failure(let failure):
            throw failure
        case .events:
            throw DaemonClientError.unexpectedResponse
        }
    }

    public func status() throws -> DaemonStatus {
        try perform(.status)
    }

    public func events(after id: Int) throws -> [BlockEvent] {
        switch try send(.events(after: id)) {
        case .events(let events):
            return events
        case .failure(let failure):
            throw failure
        case .status:
            throw DaemonClientError.unexpectedResponse
        }
    }
}
