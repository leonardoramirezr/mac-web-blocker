import Darwin
import Foundation
import WebBlockerCore

/// Takes over an installation made when the app was called FocusBlocker, keeping
/// the block list, the edit windows and whether blocking is on.
///
/// The old /etc/hosts section stays in place until the new helper replaces it
/// (see `HostsFile`), so blocking is never interrupted.
enum LegacyInstallation {
    static let daemonLabel = "com.focusblocker.daemon"
    private static let agentLabel = "com.focusblocker.agent"
    private static let authorizationRight = "com.focusblocker.admin"
    private static let pfAnchor = "com.apple/250.FocusBlocker"
    private static let pfToken = "/var/run/com.focusblocker.daemon.pf-token"
    private static let stateDirectory = "/Library/Application Support/FocusBlocker"
    private static let helper = "/Library/PrivilegedHelperTools/com.focusblocker.daemon"
    private static let daemonPlist = "/Library/LaunchDaemons/com.focusblocker.daemon.plist"
    private static let agentPlist = "/Library/LaunchAgents/com.focusblocker.agent.plist"
    private static let socket = "/var/run/com.focusblocker.daemon.sock"

    static var isPresent: Bool {
        [helper, daemonPlist, agentPlist, stateDirectory].contains { FileManager.default.fileExists(atPath: $0) }
    }

    /// Step 1, with the old helper stopped and before the new one starts: adopt its state.
    static func adoptState() throws {
        let source = stateDirectory + "/state.json"
        let destination = WebBlockerPaths.stateDirectory + "/state.json"
        var info = stat()
        guard lstat(source, &info) == 0 else { return }
        // Only trust a regular file that root owns.
        guard (info.st_mode & S_IFMT) == S_IFREG, info.st_uid == 0 else {
            throw DaemonError("\(source) is not a regular file owned by root.")
        }
        guard !FileManager.default.fileExists(atPath: destination) else { return }
        guard rename(source, destination) == 0 else { throw DaemonError.posix("rename", path: source) }
    }

    /// Step 2, once the new helper enforces the block: remove what is left of the old one.
    static func remove(consoleUserID: uid_t?) {
        // The new helper already loaded its own pf rule, so there is no gap.
        QUICFilter(tokenPath: pfToken, anchor: pfAnchor).disable()
        AdminAuthorizationVerifier(rightName: authorizationRight).removeRight()
        for path in [daemonPlist, helper, agentPlist, socket] {
            unlink(path)
        }
        rmdir(stateDirectory) // Only succeeds when it is empty.
        if let consoleUserID {
            _ = try? ProcessRunner.run("/bin/launchctl", ["bootout", "gui/\(consoleUserID)/\(agentLabel)"])
        }
        _ = try? ProcessRunner.run("/usr/bin/pkill", ["-f", "/FocusBlocker\\.app/Contents/MacOS/FocusBlocker$"])
    }
}
