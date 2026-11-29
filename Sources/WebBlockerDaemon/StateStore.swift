import Darwin
import Foundation
import WebBlockerCore

/// Persists `BlockerState` as JSON in a root-owned directory.
final class StateStore {
    let directory: String
    let fileURL: URL
    private let log = WBLog(category: "state")

    init(directory: String) {
        self.directory = directory
        fileURL = URL(fileURLWithPath: directory).appendingPathComponent("state.json")
    }

    /// Creates the directory and, when running as root, makes sure only root can write to it.
    func prepareDirectory() throws {
        var info = stat()
        if lstat(directory, &info) == 0 {
            guard (info.st_mode & S_IFMT) == S_IFDIR else {
                throw DaemonError("\(directory) exists and is not a directory.")
            }
        } else {
            try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true, attributes: [
                .posixPermissions: 0o755,
            ])
        }
        if geteuid() == 0 {
            // A user-writable state directory would let anyone edit the block list.
            guard chown(directory, 0, 0) == 0 else { throw DaemonError.posix("chown", path: directory) }
            guard chmod(directory, 0o755) == 0 else { throw DaemonError.posix("chmod", path: directory) }
        }
    }

    func load() -> BlockerState {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return BlockerState()
        }
        do {
            let data = try Data(contentsOf: fileURL)
            return try IPCCoding.makeDecoder().decode(BlockerState.self, from: data)
        } catch {
            let backup = fileURL.path + ".invalid-\(Int(Date().timeIntervalSince1970))"
            log.error("Could not read \(fileURL.path) (\(error)); moving it to \(backup) and starting fresh.")
            try? FileManager.default.moveItem(atPath: fileURL.path, toPath: backup)
            return BlockerState()
        }
    }

    func save(_ state: BlockerState) throws {
        let data = try IPCCoding.makeEncoder(pretty: true).encode(state)
        try data.write(to: fileURL, options: .atomic)
        chmod(fileURL.path, 0o644)
    }
}
