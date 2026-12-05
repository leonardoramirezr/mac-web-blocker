import Darwin

/// TCP listening sockets that claim only their own address, so other
/// processes can still listen on the same port on every address.
///
/// The block page servers listen on ports 80 and 443 of one loopback address.
/// The kernel hands each incoming connection to the listener bound to the
/// exact destination address before one bound to all addresses (`0.0.0.0` or
/// `::`), so both can coexist. But macOS refuses such a wildcard bind when the
/// existing socket belongs to another user, and the helper runs as root: its
/// two listeners would hoard ports 80 and 443 for every other process on the
/// system. On privileged ports the listener therefore sets:
///
/// * `SO_REUSESHAREUID`, which lifts that restriction for `0.0.0.0`;
/// * `SO_REUSEPORT`, which lifts it for `::` in dual-stack mode, where the
///   kernel checks this option instead.
///
/// Sharing is limited to ports below 1024. There the kernel refuses
/// unprivileged processes a bind to any specific address (`EACCES`), so no one
/// but root can listen on the block address itself and take its connections.
public enum TCPListeningSocket {
    /// Opens a TCP socket listening on `address:port`.
    public static func open(ipv4 address: String, port: UInt16, backlog: Int32 = 64) throws -> Int32 {
        let fd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else { throw SocketError.system(call: "socket", code: errno) }
        do {
            configure(fd, port: port)
            var socketAddress = try SocketIO.ipv4Address(address, port: port)
            let result = SocketIO.withSocketAddress(&socketAddress) { bind(fd, $0, $1) }
            guard result == 0 else { throw SocketError.system(call: "bind \(address):\(port)", code: errno) }
            guard listen(fd, backlog) == 0 else { throw SocketError.system(call: "listen \(address):\(port)", code: errno) }
            return fd
        } catch {
            close(fd)
            throw error
        }
    }

    /// Whether listeners on `port` let other users listen on it on all addresses.
    static func sharesPort(_ port: UInt16) -> Bool {
        (1..<1024).contains(port)
    }

    /// Sets the socket options for a listener on `port`. Must be called before `bind`.
    static func configure(_ fd: Int32, port: UInt16) {
        var options = [SO_REUSEADDR]
        if sharesPort(port) {
            options += [SO_REUSEPORT, SO_REUSESHAREUID]
        }
        for option in options {
            var enabled: Int32 = 1
            setsockopt(fd, SOL_SOCKET, option, &enabled, socklen_t(MemoryLayout<Int32>.size))
        }
    }
}
