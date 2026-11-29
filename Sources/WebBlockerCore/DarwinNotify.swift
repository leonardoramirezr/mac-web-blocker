import Dispatch
import Foundation
import notify

/// Thin wrapper over notify(3). Unlike distributed notifications, these cross
/// the boundary between the root daemon and the user's GUI session.
public enum DarwinNotify {
    public static func post(_ name: String) {
        _ = notify_post(name)
    }
}

/// Keeps a notify(3) registration alive for as long as the object exists.
public final class DarwinNotifyObserver {
    private var token: Int32 = 0
    private let isRegistered: Bool

    public init(name: String, queue: DispatchQueue = .main, handler: @escaping () -> Void) {
        let status = notify_register_dispatch(name, &token, queue) { _ in handler() }
        isRegistered = status == 0
    }

    deinit {
        if isRegistered {
            notify_cancel(token)
        }
    }
}
