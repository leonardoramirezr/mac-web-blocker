import Darwin
import Foundation
import WebBlockerCore

/// Error with a human readable message, used by the daemon and the installer.
struct DaemonError: LocalizedError {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    static func posix(_ call: String, path: String? = nil, code: Int32 = errno) -> DaemonError {
        let target = path.map { " \($0)" } ?? ""
        return DaemonError("\(call)\(target) failed: \(String(cString: strerror(code)))")
    }

    var errorDescription: String? { message }
}

struct ProcessResult {
    let status: Int32
    let output: String

    var succeeded: Bool { status == 0 }
}

enum ProcessRunner {
    /// Runs a tool and captures its combined output.
    @discardableResult
    static func run(_ executable: String, _ arguments: [String], input: Data? = nil) throws -> ProcessResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        let inputPipe = input.map { _ in Pipe() }
        process.standardInput = inputPipe ?? FileHandle.nullDevice as Any
        try process.run()
        if let input, let inputPipe {
            // Only used for a few bytes, which always fit in the pipe buffer.
            try? inputPipe.fileHandleForWriting.write(contentsOf: input)
            try? inputPipe.fileHandleForWriting.close()
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let output = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return ProcessResult(status: process.terminationStatus, output: output)
    }
}

enum DNSCache {
    /// Drops cached answers so changes to /etc/hosts apply immediately.
    static func flush() {
        _ = try? ProcessRunner.run("/usr/bin/dscacheutil", ["-flushcache"])
        _ = try? ProcessRunner.run("/usr/bin/killall", ["-HUP", "mDNSResponder"])
    }
}

/// Credentials of the process on the other end of a Unix socket.
struct PeerCredentials {
    let uid: uid_t
    let gid: gid_t

    init(uid: uid_t, gid: gid_t) {
        self.uid = uid
        self.gid = gid
    }

    init(socket fd: Int32) {
        var uid = uid_t.max
        var gid = gid_t.max
        if getpeereid(fd, &uid, &gid) != 0 {
            uid = .max
            gid = .max
        }
        self.init(uid: uid, gid: gid)
    }

    var isRoot: Bool { uid == 0 }
}

/// Runs connection handlers concurrently, refusing connections above a limit.
final class ConnectionPool: @unchecked Sendable {
    private let semaphore: DispatchSemaphore
    private let queue: DispatchQueue

    init(label: String, limit: Int) {
        semaphore = DispatchSemaphore(value: limit)
        queue = DispatchQueue(label: label, attributes: .concurrent)
    }

    /// Takes ownership of `fd`: `work` must close it.
    func handle(_ fd: Int32, _ work: @escaping (Int32) -> Void) {
        guard semaphore.wait(timeout: .now()) == .success else {
            close(fd)
            return
        }
        queue.async { [semaphore] in
            defer { semaphore.signal() }
            work(fd)
        }
    }
}

/// Accepts connections on a listening socket using a dispatch source.
final class SocketListener {
    private let source: DispatchSourceRead

    /// Takes ownership of `fd` (closed when the listener is cancelled).
    init(fd: Int32, queue: DispatchQueue, onAccept: @escaping (Int32) -> Void) {
        SocketIO.setNonBlocking(fd, true)
        source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler {
            while true {
                let client = accept(fd, nil, nil)
                guard client >= 0 else { break }
                // Accepted sockets inherit O_NONBLOCK on BSD; handlers use blocking I/O with timeouts.
                SocketIO.setNonBlocking(client, false)
                onAccept(client)
            }
        }
        source.setCancelHandler {
            close(fd)
        }
        source.resume()
    }

    func cancel() {
        source.cancel()
    }

    deinit {
        source.cancel()
    }
}

enum ListeningSocket {
    static func tcp(ipv4 address: String, port: UInt16, backlog: Int32 = 64) throws -> Int32 {
        let fd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else { throw DaemonError.posix("socket") }
        var enabled: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &enabled, socklen_t(MemoryLayout<Int32>.size))
        do {
            var socketAddress = try SocketIO.ipv4Address(address, port: port)
            let result = SocketIO.withSocketAddress(&socketAddress) { bind(fd, $0, $1) }
            guard result == 0 else { throw DaemonError.posix("bind", path: "\(address):\(port)") }
            guard listen(fd, backlog) == 0 else { throw DaemonError.posix("listen", path: "\(address):\(port)") }
            return fd
        } catch {
            close(fd)
            throw error
        }
    }

    static func unix(path: String, permissions: mode_t, backlog: Int32 = 32) throws -> Int32 {
        var info = stat()
        if lstat(path, &info) == 0 {
            guard (info.st_mode & S_IFMT) == S_IFSOCK else {
                throw DaemonError("\(path) exists and is not a socket.")
            }
            unlink(path)
        }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw DaemonError.posix("socket") }
        do {
            var socketAddress = try SocketIO.unixAddress(path: path)
            let result = SocketIO.withSocketAddress(&socketAddress) { bind(fd, $0, $1) }
            guard result == 0 else { throw DaemonError.posix("bind", path: path) }
            guard chmod(path, permissions) == 0 else { throw DaemonError.posix("chmod", path: path) }
            guard listen(fd, backlog) == 0 else { throw DaemonError.posix("listen", path: path) }
            return fd
        } catch {
            close(fd)
            throw error
        }
    }
}
