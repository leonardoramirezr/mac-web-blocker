import Darwin
import Foundation
import WebBlockerCore

/// `install` and `uninstall` commands. Both must run as root (via `sudo`, or
/// from the app through an administrator prompt).
enum Installer {
    private static let label = WebBlockerIdentifiers.daemonLabel

    // MARK: - Install

    static func install(arguments: [String]) throws {
        var appPath: String?
        var installsAgent = true
        var iterator = arguments.makeIterator()
        while let argument = iterator.next() {
            switch argument {
            case "--app":
                guard let value = iterator.next() else { throw DaemonError("Missing value for --app.") }
                appPath = value
            case "--no-agent":
                installsAgent = false
            default:
                throw DaemonError("Unknown option \(argument).")
            }
        }
        try requireRoot()

        guard let source = Bundle.main.executableURL?.resolvingSymlinksInPath().path else {
            throw DaemonError("Cannot determine the path of this executable.")
        }
        let resolvedAppPath = appPath ?? inferredAppBundle(fromHelperAt: source)
        var appExecutable: String?
        if installsAgent, let resolvedAppPath {
            let candidate = (resolvedAppPath as NSString).appendingPathComponent(WebBlockerPaths.appExecutableRelativePath)
            guard FileManager.default.isExecutableFile(atPath: candidate) else {
                throw DaemonError("\(resolvedAppPath) does not look like WebBlocker.app.")
            }
            appExecutable = candidate
        }

        step("Stopping the running helper (if any)")
        bootoutDaemon()
        let migratesLegacyInstallation = LegacyInstallation.isPresent
        if migratesLegacyInstallation {
            step("Taking over the FocusBlocker installation (the block list and edit windows are kept)")
            bootoutDaemon(LegacyInstallation.daemonLabel)
        }

        step("Installing \(WebBlockerPaths.helperExecutable)")
        try createDirectoryIfMissing("/Library/PrivilegedHelperTools", mode: 0o755)
        let destination = WebBlockerPaths.helperExecutable
        if URL(fileURLWithPath: destination).resolvingSymlinksInPath().path != source {
            try installFile(from: source, to: destination, mode: 0o755)
        }

        try createRootOwnedDirectory(WebBlockerPaths.stateDirectory)
        try createRootOwnedDirectory(WebBlockerPaths.logDirectory)
        if migratesLegacyInstallation {
            try LegacyInstallation.adoptState()
        }

        step("Registering the authorization right \(WebBlockerIdentifiers.authorizationRight)")
        do {
            try AdminAuthorizationVerifier().ensureRightDefinition()
        } catch {
            // Not fatal: the helper retries every minute while it runs.
            FileHandle.standardError.write(Data("warning: \(error.localizedDescription)\n".utf8))
        }

        step("Writing \(WebBlockerPaths.daemonPlist)")
        try writePlist(daemonPlist(), to: WebBlockerPaths.daemonPlist)

        if let appExecutable {
            step("Writing \(WebBlockerPaths.agentPlist) (starts the app at login and relaunches it if it is force quit)")
            try writePlist(agentPlist(executable: appExecutable), to: WebBlockerPaths.agentPlist)
        } else if !installsAgent {
            unlink(WebBlockerPaths.agentPlist)
        }

        step("Starting the helper")
        _ = try? ProcessRunner.run("/bin/launchctl", ["enable", "system/\(label)"])
        try bootstrapDaemon()
        try waitForSocket(timeout: 10)
        if migratesLegacyInstallation {
            LegacyInstallation.remove(consoleUserID: consoleUserID())
        }

        if appExecutable != nil {
            loadAgentInConsoleSession()
        }
        print("WebBlocker helper \(WebBlockerVersion.current) is installed and running.")
    }

    /// Loads the login agent into the current GUI session so the app is relaunched
    /// if it is force quit, without waiting for the next login. An already loaded
    /// agent is left alone, because unloading it would quit a running app.
    private static func loadAgentInConsoleSession() {
        guard let uid = consoleUserID() else { return }
        let target = "gui/\(uid)/\(WebBlockerIdentifiers.agentLabel)"
        if let loaded = try? ProcessRunner.run("/bin/launchctl", ["print", target]), loaded.succeeded {
            return
        }
        _ = try? ProcessRunner.run("/bin/launchctl", ["bootstrap", "gui/\(uid)", WebBlockerPaths.agentPlist])
    }

    /// The user logged in at the console, if any.
    private static func consoleUserID() -> uid_t? {
        var info = stat()
        guard stat("/dev/console", &info) == 0, info.st_uid != 0 else { return nil }
        return info.st_uid
    }

    // MARK: - Uninstall

    static func uninstall(arguments: [String]) throws {
        var purge = false
        for argument in arguments {
            switch argument {
            case "--purge": purge = true
            default: throw DaemonError("Unknown option \(argument).")
            }
        }
        try requireRoot()

        step("Stopping the helper")
        bootoutDaemon()
        unlink(WebBlockerPaths.daemonPlist)
        unlink(WebBlockerPaths.helperExecutable)
        unlink(WebBlockerPaths.agentPlist)
        unlink(WebBlockerPaths.socket)

        step("Removing WebBlocker entries from \(WebBlockerPaths.hostsFile)")
        do {
            if try HostsEnforcer(path: WebBlockerPaths.hostsFile).removeManagedSection() {
                DNSCache.flush()
            }
        } catch {
            FileHandle.standardError.write(Data("warning: \(error.localizedDescription)\n".utf8))
        }
        QUICFilter().disable()
        LoopbackAlias(address: BlockNetwork.loopbackAliasIPv4).remove()
        AdminAuthorizationVerifier().removeRight()

        if purge {
            step("Deleting the block list and logs")
            try? FileManager.default.removeItem(atPath: WebBlockerPaths.stateDirectory)
            try? FileManager.default.removeItem(atPath: WebBlockerPaths.logDirectory)
        }
        print("WebBlocker helper removed.\(purge ? "" : " The block list was kept in \(WebBlockerPaths.stateDirectory).")")

        // Last step: unloading the login agent quits the app if launchd started it.
        if let uid = consoleUserID() {
            _ = try? ProcessRunner.run("/bin/launchctl", ["bootout", "gui/\(uid)/\(WebBlockerIdentifiers.agentLabel)"])
        }
    }

    // MARK: - launchd

    static func daemonPlist() -> [String: Any] {
        [
            "Label": label,
            "ProgramArguments": [WebBlockerPaths.helperExecutable, "run"],
            "RunAtLoad": true,
            "KeepAlive": true,
            "ThrottleInterval": 5,
            "StandardOutPath": WebBlockerPaths.daemonLog,
            "StandardErrorPath": WebBlockerPaths.daemonLog,
            "AssociatedBundleIdentifiers": [WebBlockerIdentifiers.appBundleIdentifier],
        ]
    }

    static func agentPlist(executable: String) -> [String: Any] {
        [
            "Label": WebBlockerIdentifiers.agentLabel,
            "ProgramArguments": [executable],
            "RunAtLoad": true,
            // Relaunch the app if it is killed; a normal (authorized) quit exits with status 0.
            "KeepAlive": ["SuccessfulExit": false],
            "LimitLoadToSessionType": "Aqua",
            "ProcessType": "Interactive",
            "AssociatedBundleIdentifiers": [WebBlockerIdentifiers.appBundleIdentifier],
        ]
    }

    private static func bootoutDaemon(_ label: String = label) {
        _ = try? ProcessRunner.run("/bin/launchctl", ["bootout", "system/\(label)"])
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            guard let result = try? ProcessRunner.run("/bin/launchctl", ["print", "system/\(label)"]), result.succeeded else {
                return
            }
            usleep(200_000)
        }
    }

    private static func bootstrapDaemon() throws {
        var lastOutput = ""
        for attempt in 1...5 {
            let result = try ProcessRunner.run("/bin/launchctl", ["bootstrap", "system", WebBlockerPaths.daemonPlist])
            if result.succeeded { return }
            lastOutput = result.output
            if attempt < 5 { sleep(1) }
        }
        throw DaemonError("launchctl bootstrap failed: \(lastOutput)")
    }

    private static func waitForSocket(timeout: TimeInterval) throws {
        let client = DaemonClient(socketPath: WebBlockerPaths.socket, timeout: 2)
        let deadline = Date().addingTimeInterval(timeout)
        var lastError: Error?
        while Date() < deadline {
            do {
                _ = try client.status()
                return
            } catch {
                lastError = error
                usleep(250_000)
            }
        }
        throw DaemonError("The helper did not start: \(lastError?.localizedDescription ?? "timeout"). See \(WebBlockerPaths.daemonLog).")
    }

    // MARK: - Files

    private static func requireRoot() throws {
        guard geteuid() == 0 else {
            throw DaemonError("This command must be run as root (for example with sudo).")
        }
    }

    private static func step(_ message: String) {
        print("• \(message)")
    }

    /// `/…/WebBlocker.app/Contents/Resources/Helper/<helper>` -> `/…/WebBlocker.app`
    private static func inferredAppBundle(fromHelperAt path: String) -> String? {
        var url = URL(fileURLWithPath: path)
        for _ in 0..<4 {
            url.deleteLastPathComponent()
        }
        return url.pathExtension == "app" ? url.path : nil
    }

    private static func createDirectoryIfMissing(_ path: String, mode: Int) throws {
        guard !FileManager.default.fileExists(atPath: path) else { return }
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true, attributes: [
            .posixPermissions: mode,
            .ownerAccountID: 0,
            .groupOwnerAccountID: 0,
        ])
    }

    private static func createRootOwnedDirectory(_ path: String) throws {
        var info = stat()
        if lstat(path, &info) == 0 {
            guard (info.st_mode & S_IFMT) == S_IFDIR else { throw DaemonError("\(path) is not a directory.") }
        } else {
            try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        }
        guard chown(path, 0, 0) == 0 else { throw DaemonError.posix("chown", path: path) }
        guard chmod(path, 0o755) == 0 else { throw DaemonError.posix("chmod", path: path) }
    }

    private static func installFile(from source: String, to destination: String, mode: mode_t) throws {
        let temporary = destination + ".tmp-\(getpid())"
        unlink(temporary)
        try FileManager.default.copyItem(atPath: source, toPath: temporary)
        removexattr(temporary, "com.apple.quarantine", XATTR_NOFOLLOW)
        guard chown(temporary, 0, 0) == 0, chmod(temporary, mode) == 0 else {
            unlink(temporary)
            throw DaemonError.posix("chown/chmod", path: temporary)
        }
        guard rename(temporary, destination) == 0 else {
            unlink(temporary)
            throw DaemonError.posix("rename", path: destination)
        }
    }

    private static func writePlist(_ plist: [String: Any], to path: String) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        let temporary = path + ".tmp-\(getpid())"
        unlink(temporary)
        try data.write(to: URL(fileURLWithPath: temporary))
        guard chown(temporary, 0, 0) == 0, chmod(temporary, 0o644) == 0 else {
            unlink(temporary)
            throw DaemonError.posix("chown/chmod", path: temporary)
        }
        guard rename(temporary, path) == 0 else {
            unlink(temporary)
            throw DaemonError.posix("rename", path: path)
        }
    }
}
