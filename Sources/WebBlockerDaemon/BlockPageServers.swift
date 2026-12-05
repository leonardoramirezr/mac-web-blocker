import Darwin
import Foundation
import WebBlockerCore

/// Listens where blocked host names resolve to.
///
/// * HTTP (port 80): answers every request with the block page.
/// * HTTPS (port 443): reads the TLS ClientHello to learn the requested site
///   (SNI), records the attempt so the app can show a notice, and closes the
///   connection. Without a trusted certificate a page cannot be shown, so the
///   browser displays a connection error instead.
///
/// The listeners claim their ports on that address only: other processes can
/// still listen on ports 80 and 443 of every address (see `TCPListeningSocket`).
///
/// Must only be configured from the daemon's state queue.
final class BlockPageServers {
    typealias AccessHandler = (_ host: String, _ channel: BlockEvent.Channel) -> Void

    private let httpPort: UInt16
    private let httpsPort: UInt16
    private let onAccess: AccessHandler
    private let acceptQueue = DispatchQueue(label: "com.webblocker.daemon.block-accept")
    private let pool = ConnectionPool(label: "com.webblocker.daemon.block-connections", limit: 64)
    private let log = WBLog(category: "block-servers")

    private var http: SocketListener?
    private var https: SocketListener?
    private(set) var address: String?
    private var lastErrors: [UInt16: String] = [:]

    private let domainsLock = NSLock()
    private var domainsSnapshot: [String] = []

    init(httpPort: UInt16, httpsPort: UInt16, onAccess: @escaping AccessHandler) {
        self.httpPort = httpPort
        self.httpsPort = httpsPort
        self.onAccess = onAccess
    }

    var isHTTPRunning: Bool { http != nil }
    var isHTTPSRunning: Bool { https != nil }

    func updateDomains(_ domains: [String]) {
        domainsLock.lock()
        domainsSnapshot = domains
        domainsLock.unlock()
    }

    /// Starts (or restarts on a new address) the listeners that are not running yet.
    func ensureRunning(address newAddress: String) {
        if address != newAddress {
            stop()
            address = newAddress
        }
        if http == nil {
            http = startListener(port: httpPort) { [weak self] fd in self?.serveHTTP(fd) }
        }
        if https == nil {
            https = startListener(port: httpsPort) { [weak self] fd in self?.serveTLS(fd) }
        }
    }

    func stop() {
        http?.cancel()
        https?.cancel()
        http = nil
        https = nil
        address = nil
    }

    private func startListener(port: UInt16, handler: @escaping (Int32) -> Void) -> SocketListener? {
        guard let address else { return nil }
        do {
            let fd = try TCPListeningSocket.open(ipv4: address, port: port)
            lastErrors[port] = nil
            log.info("Listening on \(address):\(port).")
            return SocketListener(fd: fd, queue: acceptQueue) { [pool] client in
                pool.handle(client, handler)
            }
        } catch {
            let message = error.localizedDescription
            if lastErrors[port] != message {
                lastErrors[port] = message
                log.warning("Block page listener unavailable: \(message)")
            }
            return nil
        }
    }

    private func matchingDomain(for host: String?) -> String? {
        guard let host else { return nil }
        domainsLock.lock()
        let domains = domainsSnapshot
        domainsLock.unlock()
        return BlockMatcher.matchingDomain(for: host, in: domains)
    }

    private func serveHTTP(_ fd: Int32) {
        defer { close(fd) }
        SocketIO.configureStream(fd, timeout: 3)
        var buffer: [UInt8] = []
        while buffer.count < 16_384, !HTTPRequestHead.isComplete(buffer) {
            guard let chunk = try? SocketIO.readChunk(fd, maximum: 4_096), !chunk.isEmpty else { break }
            buffer += chunk
        }
        let request = HTTPRequestHead.parse(buffer)
        if let request, let host = request.host, !request.target.hasPrefix("/favicon") {
            onAccess(host, .http)
        }
        try? SocketIO.writeAll(fd, BlockPage.httpResponse(for: request, matchedDomain: matchingDomain(for: request?.host)))
    }

    private func serveTLS(_ fd: Int32) {
        defer { close(fd) }
        SocketIO.configureStream(fd, timeout: 3)
        var buffer: [UInt8] = []
        var result = ClientHelloParser.Result.needMoreData
        while buffer.count < 20_000, result == .needMoreData {
            guard let chunk = try? SocketIO.readChunk(fd, maximum: 8_192), !chunk.isEmpty else { break }
            buffer += chunk
            result = ClientHelloParser.parse(buffer)
        }
        if case .serverName(let name) = result {
            onAccess(name, .https)
        }
    }
}
