import Darwin
import Foundation
import WebBlockerCore

/// Reads and atomically rewrites the hosts file.
final class HostsEnforcer {
    let path: String

    init(path: String) {
        self.path = path
    }

    /// Makes the managed section match `domains`. Returns `true` if the file changed.
    @discardableResult
    func apply(domains: [String], ipv4: String, ipv6: String?) throws -> Bool {
        let current = try read()
        let desired = HostsFile.applying(domains: domains, ipv4: ipv4, ipv6: ipv6, to: current.content)
        guard desired != current.content else { return false }
        try write(desired, encoding: current.encoding, original: current.info)
        return true
    }

    /// Removes the managed section. Returns `true` if the file changed.
    @discardableResult
    func removeManagedSection() throws -> Bool {
        let current = try read()
        let cleaned = HostsFile.removingManagedSection(from: current.content)
        guard cleaned != current.content else { return false }
        try write(cleaned, encoding: current.encoding, original: current.info)
        return true
    }

    private struct Snapshot {
        var content: String
        var encoding: String.Encoding
        var info: stat?
    }

    private func read() throws -> Snapshot {
        var info = stat()
        guard lstat(path, &info) == 0 else {
            if errno == ENOENT {
                return Snapshot(content: "", encoding: .utf8, info: nil)
            }
            throw DaemonError.posix("lstat", path: path)
        }
        // Never follow a symbolic link here: as root that could overwrite an arbitrary file.
        guard (info.st_mode & S_IFMT) == S_IFREG else {
            throw DaemonError("\(path) is not a regular file (symbolic links are not supported).")
        }
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        if let text = String(data: data, encoding: .utf8) {
            return Snapshot(content: text, encoding: .utf8, info: info)
        }
        let text = String(data: data, encoding: .isoLatin1) ?? ""
        return Snapshot(content: text, encoding: .isoLatin1, info: info)
    }

    private func write(_ content: String, encoding: String.Encoding, original: stat?) throws {
        guard let data = content.data(using: encoding) else {
            throw DaemonError("Could not encode the new contents of \(path).")
        }
        let directory = (path as NSString).deletingLastPathComponent
        let temporary = (directory as NSString).appendingPathComponent(".\((path as NSString).lastPathComponent).webblocker.\(getpid()).tmp")
        unlink(temporary)

        let mode: mode_t = original.map { $0.st_mode & 0o7777 } ?? 0o644
        let fd = open(temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode)
        guard fd >= 0 else { throw DaemonError.posix("open", path: temporary) }

        var renamed = false
        defer {
            if !renamed { unlink(temporary) }
        }
        do {
            try SocketIO.writeAll(fd, data)
        } catch {
            close(fd)
            throw DaemonError("Could not write \(temporary): \(error.localizedDescription)")
        }
        fchmod(fd, mode)
        if geteuid() == 0, let original {
            fchown(fd, original.st_uid, original.st_gid)
        }
        fsync(fd)
        close(fd)
        guard rename(temporary, path) == 0 else { throw DaemonError.posix("rename", path: path) }
        renamed = true
    }
}
