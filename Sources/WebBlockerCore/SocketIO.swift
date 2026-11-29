import Darwin
import Foundation

public enum SocketError: Error, LocalizedError, Equatable, Sendable {
    case system(call: String, code: Int32)
    case pathTooLong(String)
    case invalidAddress(String)
    case timedOut
    case messageTooLarge

    public var errorDescription: String? {
        switch self {
        case .system(let call, let code):
            return "\(call) failed: \(String(cString: strerror(code))) (errno \(code))"
        case .pathTooLong(let path):
            return "Socket path is too long: \(path)"
        case .invalidAddress(let address):
            return "Invalid address: \(address)"
        case .timedOut:
            return "The operation timed out."
        case .messageTooLarge:
            return "The message is too large."
        }
    }

    public var errnoCode: Int32? {
        if case .system(_, let code) = self { return code }
        return nil
    }
}

/// Small helpers around BSD sockets used by both the daemon and its clients.
public enum SocketIO {
    public static func unixAddress(path: String) throws -> sockaddr_un {
        var address = sockaddr_un()
        let pathBytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard pathBytes.count < capacity else { throw SocketError.pathTooLong(path) }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            buffer.copyBytes(from: pathBytes)
            buffer[pathBytes.count] = 0
        }
        return address
    }

    public static func ipv4Address(_ text: String, port: UInt16) throws -> sockaddr_in {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        guard inet_pton(AF_INET, text, &address.sin_addr) == 1 else { throw SocketError.invalidAddress(text) }
        return address
    }

    /// Calls `body` with `address` reinterpreted as a generic `sockaddr`.
    public static func withSocketAddress<Address, Result>(
        _ address: inout Address,
        _ body: (UnsafePointer<sockaddr>, socklen_t) throws -> Result
    ) rethrows -> Result {
        try withUnsafePointer(to: &address) { pointer in
            try pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                try body(socketAddress, socklen_t(MemoryLayout<Address>.size))
            }
        }
    }

    public static func connectUnix(_ fd: Int32, path: String) throws {
        var address = try unixAddress(path: path)
        let result = withSocketAddress(&address) { Darwin.connect(fd, $0, $1) }
        guard result == 0 else { throw SocketError.system(call: "connect", code: errno) }
    }

    /// Disables SIGPIPE and sets read/write timeouts.
    public static func configureStream(_ fd: Int32, timeout: TimeInterval) {
        var enabled: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size))
        let seconds = max(0, timeout)
        var value = timeval(tv_sec: Int(seconds), tv_usec: Int32((seconds - floor(seconds)) * 1_000_000))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &value, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &value, socklen_t(MemoryLayout<timeval>.size))
    }

    public static func setNonBlocking(_ fd: Int32, _ enabled: Bool) {
        let flags = fcntl(fd, F_GETFL)
        guard flags >= 0 else { return }
        _ = fcntl(fd, F_SETFL, enabled ? (flags | O_NONBLOCK) : (flags & ~O_NONBLOCK))
    }

    public static func writeAll(_ fd: Int32, _ data: Data) throws {
        try data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            guard let base = buffer.baseAddress else { return }
            var offset = 0
            while offset < buffer.count {
                let written = Darwin.write(fd, base + offset, buffer.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    if errno == EAGAIN || errno == EWOULDBLOCK { throw SocketError.timedOut }
                    throw SocketError.system(call: "write", code: errno)
                }
                offset += written
            }
        }
    }

    /// Reads at most `maximum` bytes. Returns an empty array at end of stream.
    public static func readChunk(_ fd: Int32, maximum: Int = 16_384) throws -> [UInt8] {
        var buffer = [UInt8](repeating: 0, count: maximum)
        while true {
            let count = buffer.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, maximum) }
            if count >= 0 {
                return Array(buffer.prefix(count))
            }
            if errno == EINTR { continue }
            if errno == EAGAIN || errno == EWOULDBLOCK { throw SocketError.timedOut }
            throw SocketError.system(call: "read", code: errno)
        }
    }

    /// Reads until end of stream.
    public static func readToEnd(_ fd: Int32, limit: Int) throws -> Data {
        var data = Data()
        while true {
            let chunk = try readChunk(fd, maximum: 65_536)
            if chunk.isEmpty { return data }
            data.append(contentsOf: chunk)
            if data.count > limit { throw SocketError.messageTooLarge }
        }
    }

    /// Reads until the first newline (excluded) or end of stream.
    public static func readLine(_ fd: Int32, limit: Int) throws -> Data {
        var data = Data()
        while true {
            let chunk = try readChunk(fd, maximum: 65_536)
            if chunk.isEmpty { return data }
            if let newline = chunk.firstIndex(of: 0x0A) {
                data.append(contentsOf: chunk[..<newline])
                return data
            }
            data.append(contentsOf: chunk)
            if data.count > limit { throw SocketError.messageTooLarge }
        }
    }
}
