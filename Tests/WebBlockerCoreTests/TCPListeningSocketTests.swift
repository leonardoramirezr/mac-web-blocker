import Darwin
import Testing
@testable import WebBlockerCore

@Suite("TCP listening sockets")
struct TCPListeningSocketTests {
    @Test func sharesOnlyPrivilegedPorts() {
        #expect(TCPListeningSocket.sharesPort(80))
        #expect(TCPListeningSocket.sharesPort(443))
        #expect(!TCPListeningSocket.sharesPort(0))
        #expect(!TCPListeningSocket.sharesPort(8443))
    }

    /// Without these options, macOS refuses unprivileged processes a listener
    /// on all addresses of ports 80 and 443 while the root helper listens on
    /// the block address: SO_REUSESHAREUID covers 0.0.0.0, SO_REUSEPORT the
    /// dual-stack ::. Checking this for real needs a socket owned by root,
    /// which `make verify-ports` does with the installed helper.
    @Test func privilegedPortsAreSharedWithOtherUsers() throws {
        let fd = try makeSocket()
        defer { close(fd) }
        TCPListeningSocket.configure(fd, port: 443)
        #expect(isEnabled(fd, SO_REUSEADDR))
        #expect(isEnabled(fd, SO_REUSEPORT))
        #expect(isEnabled(fd, SO_REUSESHAREUID))
    }

    @Test func otherPortsAreNotShared() throws {
        let fd = try makeSocket()
        defer { close(fd) }
        TCPListeningSocket.configure(fd, port: 8443)
        #expect(isEnabled(fd, SO_REUSEADDR))
        #expect(!isEnabled(fd, SO_REUSEPORT))
        #expect(!isEnabled(fd, SO_REUSESHAREUID))
    }

    /// A server listening on every address (here `::`, dual-stack, as servers
    /// listening on ":port" do) coexists with the block listener: connections
    /// to the block address still reach the block listener, all others the server.
    @Test func connectionsReachTheListenerOfTheirExactAddress() throws {
        let blockListener = try TCPListeningSocket.open(ipv4: "127.0.0.1", port: 0)
        defer { close(blockListener) }
        let port = try localPort(of: blockListener)
        let serverListener = try listenOnAllAddresses(port: port)
        defer { close(serverListener) }

        let toBlockAddress = try connectIPv4(port: port)
        defer { close(toBlockAddress) }
        #expect(hasPendingConnection(blockListener, timeout: 2_000))
        #expect(!hasPendingConnection(serverListener, timeout: 0))

        let toOtherAddress = try connectIPv6Loopback(port: port)
        defer { close(toOtherAddress) }
        #expect(hasPendingConnection(serverListener, timeout: 2_000))
    }
}

private func makeSocket(family: Int32 = AF_INET) throws -> Int32 {
    let fd = socket(family, SOCK_STREAM, IPPROTO_TCP)
    guard fd >= 0 else { throw SocketError.system(call: "socket", code: errno) }
    return fd
}

private func isEnabled(_ fd: Int32, _ option: Int32) -> Bool {
    var value: Int32 = 0
    var length = socklen_t(MemoryLayout<Int32>.size)
    return getsockopt(fd, SOL_SOCKET, option, &value, &length) == 0 && value != 0
}

private func localPort(of fd: Int32) throws -> UInt16 {
    var address = sockaddr_in()
    var length = socklen_t(MemoryLayout<sockaddr_in>.size)
    let result = withUnsafeMutablePointer(to: &address) { pointer in
        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
    }
    guard result == 0 else { throw SocketError.system(call: "getsockname", code: errno) }
    return UInt16(bigEndian: address.sin_port)
}

/// Like an unprivileged server: `::` with IPv4 mapped in, and only SO_REUSEADDR.
private func listenOnAllAddresses(port: UInt16) throws -> Int32 {
    let fd = try makeSocket(family: AF_INET6)
    var enabled: Int32 = 1
    var disabled: Int32 = 0
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &enabled, socklen_t(MemoryLayout<Int32>.size))
    setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &disabled, socklen_t(MemoryLayout<Int32>.size))
    var address = sockaddr_in6()
    address.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
    address.sin6_family = sa_family_t(AF_INET6)
    address.sin6_port = port.bigEndian
    guard SocketIO.withSocketAddress(&address, { bind(fd, $0, $1) }) == 0, listen(fd, 8) == 0 else {
        let code = errno
        close(fd)
        throw SocketError.system(call: "listen [::]:\(port)", code: code)
    }
    return fd
}

private func connectIPv4(port: UInt16) throws -> Int32 {
    var address = try SocketIO.ipv4Address("127.0.0.1", port: port)
    let fd = try makeSocket()
    guard SocketIO.withSocketAddress(&address, { Darwin.connect(fd, $0, $1) }) == 0 else {
        let code = errno
        close(fd)
        throw SocketError.system(call: "connect 127.0.0.1:\(port)", code: code)
    }
    return fd
}

private func connectIPv6Loopback(port: UInt16) throws -> Int32 {
    var address = sockaddr_in6()
    address.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
    address.sin6_family = sa_family_t(AF_INET6)
    address.sin6_port = port.bigEndian
    address.sin6_addr = in6addr_loopback
    let fd = try makeSocket(family: AF_INET6)
    guard SocketIO.withSocketAddress(&address, { Darwin.connect(fd, $0, $1) }) == 0 else {
        let code = errno
        close(fd)
        throw SocketError.system(call: "connect [::1]:\(port)", code: code)
    }
    return fd
}

private func hasPendingConnection(_ listener: Int32, timeout milliseconds: Int32) -> Bool {
    var entry = pollfd(fd: listener, events: Int16(POLLIN), revents: 0)
    return poll(&entry, 1, milliseconds) == 1 && entry.revents & Int16(POLLIN) != 0
}
