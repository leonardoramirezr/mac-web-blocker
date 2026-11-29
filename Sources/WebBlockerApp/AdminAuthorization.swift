import WebBlockerCore
import Foundation
import Security

/// Administrator authorization obtained from the user. Send `externalForm`
/// to the daemon, then call `invalidate()`.
final class AuthorizationGrant: @unchecked Sendable {
    private let reference: AuthorizationRef
    private let lock = NSLock()
    private var isInvalidated = false
    let externalForm: Data

    init(reference: AuthorizationRef, externalForm: Data) {
        self.reference = reference
        self.externalForm = externalForm
    }

    func invalidate() {
        lock.lock()
        defer { lock.unlock() }
        guard !isInvalidated else { return }
        isInvalidated = true
        AuthorizationFree(reference, [.destroyRights])
    }

    deinit {
        invalidate()
    }
}

/// Shows the standard macOS administrator password dialog.
enum AdminAuthorization {
    enum Failure: LocalizedError {
        case canceled
        case denied
        case failed(OSStatus)

        var errorDescription: String? {
            switch self {
            case .canceled: return "The request was canceled."
            case .denied: return "Administrator authorization was denied."
            case .failed(let status): return "Authorization failed (OSStatus \(status))."
            }
        }
    }

    /// Asks for an administrator password. Runs off the main thread because the
    /// call blocks until the user answers the dialog.
    static func request(prompt: String, rightName: String = WebBlockerIdentifiers.authorizationRight) async throws -> AuthorizationGrant {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    continuation.resume(returning: try requestSynchronously(prompt: prompt, rightName: rightName))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func requestSynchronously(prompt: String, rightName: String) throws -> AuthorizationGrant {
        var created: AuthorizationRef?
        var status = AuthorizationCreate(nil, nil, [], &created)
        guard status == errAuthorizationSuccess, let reference = created else { throw Failure.failed(status) }

        status = rightName.withCString { namePointer in
            kAuthorizationEnvironmentPrompt.withCString { promptKeyPointer in
                prompt.withCString { promptPointer in
                    var rightItem = AuthorizationItem(name: namePointer, valueLength: 0, value: nil, flags: 0)
                    var promptItem = AuthorizationItem(
                        name: promptKeyPointer,
                        valueLength: strlen(promptPointer),
                        value: UnsafeMutableRawPointer(mutating: promptPointer),
                        flags: 0
                    )
                    return withUnsafeMutablePointer(to: &rightItem) { rightPointer in
                        withUnsafeMutablePointer(to: &promptItem) { promptItemPointer in
                            var rights = AuthorizationRights(count: 1, items: rightPointer)
                            var environment = AuthorizationEnvironment(count: 1, items: promptItemPointer)
                            // Pre-authorize: obtain the credential now so the daemon can
                            // verify it later without showing any UI.
                            return AuthorizationCopyRights(
                                reference,
                                &rights,
                                &environment,
                                [.interactionAllowed, .extendRights, .preAuthorize],
                                nil
                            )
                        }
                    }
                }
            }
        }

        guard status == errAuthorizationSuccess else {
            AuthorizationFree(reference, [.destroyRights])
            switch status {
            case errAuthorizationCanceled: throw Failure.canceled
            case errAuthorizationDenied: throw Failure.denied
            default: throw Failure.failed(status)
            }
        }

        var form = AuthorizationExternalForm()
        status = AuthorizationMakeExternalForm(reference, &form)
        guard status == errAuthorizationSuccess else {
            AuthorizationFree(reference, [.destroyRights])
            throw Failure.failed(status)
        }
        let data = withUnsafeBytes(of: &form) { Data($0) }
        return AuthorizationGrant(reference: reference, externalForm: data)
    }
}
