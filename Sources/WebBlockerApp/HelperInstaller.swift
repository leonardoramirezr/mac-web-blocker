import AppKit
import WebBlockerCore
import Foundation

/// Installs and removes the privileged helper by running the helper binary
/// bundled in the app (`install` / `uninstall`) with administrator privileges.
@MainActor
enum HelperInstaller {
    enum Failure: LocalizedError {
        case canceled
        case missingHelper
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .canceled: return "The installation was canceled."
            case .missingHelper: return "The helper is missing from the app bundle. Rebuild WebBlocker.app with `make app`."
            case .failed(let message): return message
            }
        }
    }

    static var embeddedHelperPath: String? {
        let path = Bundle.main.bundleURL.appendingPathComponent(WebBlockerPaths.embeddedHelperRelativePath).path
        return FileManager.default.isExecutableFile(atPath: path) ? path : nil
    }

    nonisolated static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: WebBlockerPaths.daemonPlist)
    }

    /// Whether the login agent launches a different copy of the app (for
    /// example because the app was moved after installing the helper).
    static var agentLaunchesAnotherCopy: Bool {
        guard let data = FileManager.default.contents(atPath: WebBlockerPaths.agentPlist),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let program = (plist["ProgramArguments"] as? [String])?.first,
              let current = Bundle.main.executablePath else {
            return false
        }
        func resolved(_ path: String) -> String {
            URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        }
        return resolved(program) != resolved(current)
    }

    static func install() throws {
        guard let helper = embeddedHelperPath else { throw Failure.missingHelper }
        try runWithAdministratorPrivileges(
            [helper, "install", "--app", Bundle.main.bundlePath],
            prompt: "WebBlocker wants to install its blocking helper."
        )
    }

    static func uninstall() throws {
        let helper = embeddedHelperPath ?? WebBlockerPaths.helperExecutable
        try runWithAdministratorPrivileges(
            [helper, "uninstall"],
            prompt: "WebBlocker wants to remove its blocking helper."
        )
    }

    /// Uses AppleScript's `do shell script … with administrator privileges`,
    /// which shows the standard password dialog on behalf of the app.
    private static func runWithAdministratorPrivileges(_ command: [String], prompt: String) throws {
        let shellCommand = command.map(shellQuoted).joined(separator: " ")
        let source = "do shell script \(appleScriptLiteral(shellCommand)) with prompt \(appleScriptLiteral(prompt)) with administrator privileges"
        guard let script = NSAppleScript(source: source) else {
            throw Failure.failed("Could not prepare the installer.")
        }
        var errorInfo: NSDictionary?
        script.executeAndReturnError(&errorInfo)
        guard let errorInfo else { return }
        if errorInfo[NSAppleScript.errorNumber] as? Int == -128 {
            throw Failure.canceled
        }
        throw Failure.failed(errorInfo[NSAppleScript.errorMessage] as? String ?? "The helper installer failed.")
    }

    static func shellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func appleScriptLiteral(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
