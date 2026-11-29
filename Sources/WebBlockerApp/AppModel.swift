import AppKit
import Combine
import WebBlockerCore
import Foundation

/// State of the app and every user action. The daemon is the source of truth;
/// this model mirrors its status and forwards requests to it.
@MainActor
final class AppModel: ObservableObject {
    enum HelperState: Equatable {
        case checking
        case notInstalled
        case unreachable(String)
        case running
    }

    enum Activity: Equatable {
        case idle
        case installing
        case uninstalling
    }

    @Published private(set) var helperState: HelperState = .checking
    @Published private(set) var status: DaemonStatus?
    @Published private(set) var isHelperOutdated = false
    @Published private(set) var activity: Activity = .idle
    /// Refreshed regularly so time based texts stay current.
    @Published private(set) var now = Date()
    @Published var showsBlockAlerts: Bool {
        didSet { UserDefaults.standard.set(showsBlockAlerts, forKey: Self.showsBlockAlertsKey) }
    }

    /// Called with new attempts to open blocked sites.
    var onBlockEvents: (([BlockEvent]) -> Void)?
    /// Presents an error to the user (title, message).
    var errorPresenter: ((String, String) -> Void)?

    /// `true` when talking to a development daemon through `WEBBLOCKER_SOCKET`.
    let usesCustomSocket: Bool
    private let client: DaemonClient?
    private let embeddedHelperDigest: String?
    private var agentLaunchesAnotherCopy = false
    private var observers: [DarwinNotifyObserver] = []
    private var timer: Timer?
    private var lastInstanceID: UUID?
    private var lastSeenEventID = 0
    private var isRefreshing = false
    private var needsAnotherRefresh = false
    private let log = WBLog(category: "app")

    private static let showsBlockAlertsKey = "ShowsBlockAlerts"

    init(client: DaemonClient?, usesCustomSocket: Bool, embeddedHelperDigest: String?) {
        self.client = client
        self.usesCustomSocket = usesCustomSocket
        self.embeddedHelperDigest = embeddedHelperDigest
        showsBlockAlerts = UserDefaults.standard.object(forKey: Self.showsBlockAlertsKey) as? Bool ?? true
    }

    static func live() -> AppModel {
        let usesCustomSocket = ProcessInfo.processInfo.environment[DaemonClient.socketEnvironmentKey] != nil
        let digest = HelperInstaller.embeddedHelperPath.flatMap(FileDigest.sha256(ofFileAt:))
        let model = AppModel(client: DaemonClient(), usesCustomSocket: usesCustomSocket, embeddedHelperDigest: digest)
        model.agentLaunchesAnotherCopy = !usesCustomSocket && HelperInstaller.agentLaunchesAnotherCopy
        return model
    }

    /// Model with fixed data, used to render previews and snapshots.
    static func preview(status: DaemonStatus?, helperState: HelperState, activity: Activity = .idle) -> AppModel {
        let model = AppModel(client: nil, usesCustomSocket: false, embeddedHelperDigest: nil)
        model.status = status
        model.helperState = helperState
        model.activity = activity
        if let serverTime = status?.serverTime {
            model.now = serverTime
        }
        return model
    }

    // MARK: - Lifecycle

    func start() {
        let refresh: () -> Void = { [weak self] in
            Task { @MainActor in self?.scheduleRefresh() }
        }
        observers = [
            DarwinNotifyObserver(name: WebBlockerIdentifiers.stateChangedNotification, handler: refresh),
            DarwinNotifyObserver(name: WebBlockerIdentifiers.blockEventNotification, handler: refresh),
        ]
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.now = Date()
                self?.scheduleRefresh()
            }
        }
        scheduleRefresh()
    }

    func scheduleRefresh() {
        Task { await refresh() }
    }

    func refresh() async {
        guard let client else { return }
        if isRefreshing {
            needsAnotherRefresh = true
            return
        }
        isRefreshing = true
        repeat {
            needsAnotherRefresh = false
            await refreshOnce(using: client)
        } while needsAnotherRefresh
        isRefreshing = false
    }

    private func refreshOnce(using client: DaemonClient) async {
        do {
            let status = try await Self.background { try client.status() }
            apply(status)
            await deliverNewEvents(for: status, using: client)
        } catch {
            status = nil
            if !usesCustomSocket && !HelperInstaller.isInstalled {
                helperState = .notInstalled
            } else {
                helperState = .unreachable(error.localizedDescription)
            }
        }
    }

    private func apply(_ status: DaemonStatus) {
        self.status = status
        helperState = .running
        now = Date()
        if usesCustomSocket {
            isHelperOutdated = false
        } else if let embeddedHelperDigest, let helperDigest = status.helperDigest {
            isHelperOutdated = embeddedHelperDigest != helperDigest || agentLaunchesAnotherCopy
        } else {
            isHelperOutdated = status.daemonVersion != WebBlockerVersion.current || agentLaunchesAnotherCopy
        }
    }

    private func deliverNewEvents(for status: DaemonStatus, using client: DaemonClient) async {
        guard lastInstanceID == status.instanceID else {
            // First contact (or the helper restarted): only report attempts from now on.
            lastInstanceID = status.instanceID
            lastSeenEventID = status.lastEventID
            return
        }
        guard status.lastEventID > lastSeenEventID else { return }
        let after = lastSeenEventID
        lastSeenEventID = status.lastEventID
        guard showsBlockAlerts,
              let events = try? await Self.background({ try client.events(after: after) }),
              !events.isEmpty else { return }
        onBlockEvents?(events)
    }

    // MARK: - Sites

    /// Returns an error message, or `nil` on success.
    func addSite(_ input: String) async -> String? {
        do {
            try await perform(.addSite(input: input))
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Returns an error message, or `nil` on success.
    func updateSite(id: UUID, input: String) async -> String? {
        do {
            try await perform(.updateSite(id: id, input: input))
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func removeSite(id: UUID) async {
        do {
            try await perform(.removeSite(id: id))
        } catch {
            present("Could not remove the site", error)
        }
    }

    // MARK: - Blocking

    func activate() async {
        do {
            try await perform(.activate)
        } catch {
            present("Could not turn on blocking", error)
        }
    }

    func deactivate() async {
        guard status?.isActive == true else { return }
        do {
            let grant = try await AdminAuthorization.request(prompt: "WebBlocker needs an administrator password to turn off blocking.")
            defer { grant.invalidate() }
            try await perform(.deactivate(authorization: grant.externalForm))
        } catch AdminAuthorization.Failure.canceled {
            return
        } catch {
            present("Could not turn off blocking", error)
        }
    }

    // MARK: - Edit windows

    /// Saves the edit windows, asking for an administrator password when outside of an edit window.
    func saveEditWindows(_ windows: [EditWindow]) async -> Bool {
        let prompt = "WebBlocker needs an administrator password to change edit windows outside of an edit window."
        do {
            if status?.editAccess.allowsEditing == true {
                do {
                    try await perform(.setEditWindows(windows: windows, authorization: nil))
                    return true
                } catch let failure as DaemonFailure where failure.code == .authorizationRequired {
                    // The edit window closed in the meantime; fall through to the administrator path.
                }
            }
            let grant = try await AdminAuthorization.request(prompt: prompt)
            defer { grant.invalidate() }
            try await perform(.setEditWindows(windows: windows, authorization: grant.externalForm))
            return true
        } catch AdminAuthorization.Failure.canceled {
            return false
        } catch {
            present("Could not save the edit windows", error)
            return false
        }
    }

    // MARK: - Quitting

    /// Quitting while blocking is (or may be) active needs an administrator.
    var requiresAdministratorToQuit: Bool {
        switch helperState {
        case .notInstalled:
            return false
        case .running:
            return status?.isActive ?? true
        case .checking, .unreachable:
            return true
        }
    }

    /// Asks for an administrator password and turns blocking off. Returns whether the app may quit.
    func authorizeQuit() async -> Bool {
        let grant: AuthorizationGrant
        do {
            grant = try await AdminAuthorization.request(prompt: "WebBlocker needs an administrator password to quit while blocking is on.")
        } catch {
            return false
        }
        defer { grant.invalidate() }
        guard status?.isActive != false else { return true }
        do {
            try await perform(.deactivate(authorization: grant.externalForm))
        } catch {
            // The administrator was verified, so quitting is allowed; blocking simply stays on.
            log.error("Could not turn off blocking before quitting: \(error.localizedDescription)")
            present("Blocking is still on", error)
        }
        return true
    }

    // MARK: - Helper

    func installHelper() async {
        activity = .installing
        // Let the UI show the progress state before the (blocking) password dialog appears.
        try? await Task.sleep(nanoseconds: 100_000_000)
        do {
            try HelperInstaller.install()
        } catch HelperInstaller.Failure.canceled {
        } catch {
            present("Could not install the helper", error)
        }
        activity = .idle
        lastInstanceID = nil
        if !usesCustomSocket {
            agentLaunchesAnotherCopy = HelperInstaller.agentLaunchesAnotherCopy
        }
        await refresh()
    }

    func uninstallHelper() async {
        activity = .uninstalling
        try? await Task.sleep(nanoseconds: 100_000_000)
        do {
            try HelperInstaller.uninstall()
        } catch HelperInstaller.Failure.canceled {
        } catch {
            present("Could not uninstall the helper", error)
        }
        activity = .idle
        await refresh()
    }

    // MARK: - Helpers

    @discardableResult
    private func perform(_ request: DaemonRequest) async throws -> DaemonStatus {
        guard let client else { throw DaemonClientError.daemonUnavailable("preview mode") }
        let status = try await Self.background { try client.perform(request) }
        apply(status)
        return status
    }

    private func present(_ title: String, _ error: Error) {
        errorPresenter?(title, error.localizedDescription)
    }

    nonisolated static func background<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    continuation.resume(returning: try work())
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
