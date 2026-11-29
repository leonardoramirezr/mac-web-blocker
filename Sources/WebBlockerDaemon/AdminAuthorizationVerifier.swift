import Foundation
import WebBlockerCore
import Security

/// Verifies that a client obtained administrator authorization.
///
/// The app asks the user for an administrator password through Authorization
/// Services and sends the resulting `AuthorizationExternalForm` to the daemon,
/// which checks it here without any user interaction.
final class AdminAuthorizationVerifier {
    let rightName: String
    private let log = WBLog(category: "authorization")

    init(rightName: String = WebBlockerIdentifiers.authorizationRight) {
        self.rightName = rightName
    }

    /// Definition of the right: an administrator must authenticate, and the
    /// credential is neither shared with other processes nor granted to root
    /// automatically.
    static let definition: [String: Any] = [
        "class": "user",
        "group": "admin",
        "shared": false,
        "allow-root": false,
        "authenticate-user": true,
        "session-owner": false,
        "timeout": 30,
        "tries": 10000,
        "version": 1,
        "comment": "Used by WebBlocker to require an administrator password to turn off blocking, quit while blocking is active, or change edit windows outside of an edit window.",
    ]

    static func isAcceptable(_ definition: [String: Any]) -> Bool {
        definition["class"] as? String == "user"
            && definition["group"] as? String == "admin"
            && (definition["shared"] as? Bool) == false
            && (definition["allow-root"] as? Bool ?? false) == false
            && (definition["authenticate-user"] as? Bool ?? true) == true
            && (definition["timeout"] as? Int ?? Int.max) <= 300
    }

    /// Creates or repairs the right in the authorization database. Requires root.
    ///
    /// Anyone may add a right that does not exist yet, so the daemon re-checks
    /// the definition regularly instead of trusting whatever is registered.
    func ensureRightDefinition() throws {
        var current: CFDictionary?
        if AuthorizationRightGet(rightName, &current) == errAuthorizationSuccess,
           let existing = current as? [String: Any],
           Self.isAcceptable(existing) {
            return
        }
        var reference: AuthorizationRef?
        guard AuthorizationCreate(nil, nil, [], &reference) == errAuthorizationSuccess, let reference else {
            throw DaemonError("AuthorizationCreate failed.")
        }
        defer { AuthorizationFree(reference, []) }
        let status = AuthorizationRightSet(
            reference,
            rightName,
            Self.definition as CFDictionary,
            "WebBlocker needs an administrator password." as CFString,
            nil,
            nil
        )
        guard status == errAuthorizationSuccess else {
            throw DaemonError("Could not register the authorization right \(rightName) (OSStatus \(status)).")
        }
        log.info("Registered authorization right \(rightName).")
    }

    func removeRight() {
        var reference: AuthorizationRef?
        guard AuthorizationCreate(nil, nil, [], &reference) == errAuthorizationSuccess, let reference else { return }
        defer { AuthorizationFree(reference, []) }
        _ = AuthorizationRightRemove(reference, rightName)
    }

    /// Returns `true` if the external form carries administrator authorization for the right.
    func verify(_ externalForm: Data) -> Bool {
        guard externalForm.count == Int(kAuthorizationExternalFormLength) else { return false }
        var form = AuthorizationExternalForm()
        withUnsafeMutableBytes(of: &form) { buffer in
            _ = externalForm.copyBytes(to: buffer)
        }
        var reference: AuthorizationRef?
        guard AuthorizationCreateFromExternalForm(&form, &reference) == errAuthorizationSuccess, let reference else {
            return false
        }
        // Destroying the rights afterwards makes every authorization single-use.
        defer { AuthorizationFree(reference, [.destroyRights]) }

        let status: OSStatus = rightName.withCString { name in
            var item = AuthorizationItem(name: name, valueLength: 0, value: nil, flags: 0)
            return withUnsafeMutablePointer(to: &item) { itemPointer in
                var rights = AuthorizationRights(count: 1, items: itemPointer)
                return AuthorizationCopyRights(reference, &rights, nil, [.extendRights], nil)
            }
        }
        if status != errAuthorizationSuccess {
            log.warning("Administrator authorization rejected (OSStatus \(status)).")
        }
        return status == errAuthorizationSuccess
    }
}
