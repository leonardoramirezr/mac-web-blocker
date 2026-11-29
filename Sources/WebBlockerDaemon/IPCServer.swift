import Darwin
import Foundation
import WebBlockerCore

/// Serves the JSON-lines protocol on a Unix socket: one request per connection.
final class IPCServer {
    typealias Handler = (DaemonRequest, PeerCredentials) -> DaemonResponse

    private let handler: Handler
    private let acceptQueue = DispatchQueue(label: "com.webblocker.daemon.ipc-accept")
    private let pool = ConnectionPool(label: "com.webblocker.daemon.ipc-connections", limit: 32)
    private var listener: SocketListener?

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    func start(path: String) throws {
        // Any local user may connect; every request is checked against the rules
        // and privileged requests need administrator authorization.
        let fd = try ListeningSocket.unix(path: path, permissions: 0o666)
        listener = SocketListener(fd: fd, queue: acceptQueue) { [pool, handler] client in
            pool.handle(client) { fd in
                IPCServer.serve(fd, handler: handler)
            }
        }
    }

    private static func serve(_ fd: Int32, handler: Handler) {
        defer { close(fd) }
        SocketIO.configureStream(fd, timeout: 5)
        let peer = PeerCredentials(socket: fd)

        let response: DaemonResponse
        do {
            let line = try SocketIO.readLine(fd, limit: 1 << 20)
            let envelope = try IPCCoding.makeDecoder().decode(RequestEnvelope.self, from: line)
            if envelope.protocolVersion != WebBlockerVersion.protocolVersion {
                response = .failure(DaemonFailure(
                    .unsupportedProtocol,
                    "The helper speaks protocol \(WebBlockerVersion.protocolVersion) but the client sent \(envelope.protocolVersion). Reinstall the helper."
                ))
            } else {
                response = handler(envelope.request, peer)
            }
        } catch {
            response = .failure(DaemonFailure(.badRequest, "Malformed request: \(error.localizedDescription)"))
        }

        guard var data = try? IPCCoding.makeEncoder().encode(response) else { return }
        data.append(0x0A)
        try? SocketIO.writeAll(fd, data)
    }
}
