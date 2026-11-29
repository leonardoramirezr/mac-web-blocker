import Foundation

/// A change requested by a client.
public enum BlockerMutation: Sendable, Equatable {
    case addSite(input: String)
    case updateSite(id: UUID, input: String)
    case removeSite(id: UUID)
    case activate
    case deactivate
    case setEditWindows([EditWindow])
}

/// Result of checking whether the caller proved administrator rights.
public enum AdministratorCheck: Sendable, Equatable {
    case granted
    /// No authorization was supplied.
    case missing
    /// Authorization was supplied but did not grant the right.
    case denied
}

/// The rules of WebBlocker, independent of any I/O so they can be unit tested:
///
/// * Sites can be added at any time.
/// * Sites can only be edited or removed while an edit window is open
///   (or while no edit windows are configured at all).
/// * Blocking can be turned on at any time, but turning it off requires an administrator.
/// * Edit windows can be changed while an edit window is open (or none are configured);
///   otherwise an administrator must approve the change.
public struct BlockerPolicy: Sendable {
    public static let maximumSites = 1000
    public static let maximumEditWindows = 50

    public var calendar: Calendar

    public init(calendar: Calendar = EditSchedule.makeCalendar()) {
        self.calendar = calendar
    }

    public func editAccess(for state: BlockerState, at date: Date) -> EditAccess {
        EditSchedule(windows: state.editWindows, calendar: calendar).access(at: date)
    }

    /// Applies `mutation` to `state` or throws a `DaemonFailure` explaining why it is not allowed.
    ///
    /// `administratorCheck` is only evaluated when the mutation actually needs it,
    /// so callers can defer the (comparatively expensive) authorization check.
    public func apply(
        _ mutation: BlockerMutation,
        to state: inout BlockerState,
        at date: Date,
        administratorCheck: () -> AdministratorCheck
    ) throws {
        switch mutation {
        case .addSite(let input):
            let domain = try normalize(input)
            if state.sites.contains(where: { $0.domain == domain }) {
                throw DaemonFailure(.duplicate, "\(domain) is already on the block list.")
            }
            guard state.sites.count < Self.maximumSites else {
                throw DaemonFailure(.limitReached, "The block list is full (\(Self.maximumSites) sites).")
            }
            state.sites.append(BlockedSite(domain: domain, addedAt: date))

        case .updateSite(let id, let input):
            try requireEditAccess(state, at: date, action: "edited")
            guard let index = state.sites.firstIndex(where: { $0.id == id }) else {
                throw DaemonFailure(.notFound, "That site is no longer on the block list.")
            }
            let domain = try normalize(input)
            if state.sites.contains(where: { $0.domain == domain && $0.id != id }) {
                throw DaemonFailure(.duplicate, "\(domain) is already on the block list.")
            }
            state.sites[index].domain = domain

        case .removeSite(let id):
            try requireEditAccess(state, at: date, action: "removed")
            guard let index = state.sites.firstIndex(where: { $0.id == id }) else {
                throw DaemonFailure(.notFound, "That site is no longer on the block list.")
            }
            state.sites.remove(at: index)

        case .activate:
            guard !state.isActive else { return }
            state.isActive = true
            state.activatedAt = date

        case .deactivate:
            guard state.isActive else { return }
            try requireAdministrator(administratorCheck(), reason: "turn off blocking")
            state.isActive = false
            state.activatedAt = nil

        case .setEditWindows(let windows):
            let validated = try Self.validated(windows)
            if !editAccess(for: state, at: date).allowsEditing {
                try requireAdministrator(
                    administratorCheck(),
                    reason: "change edit windows outside of an edit window"
                )
            }
            state.editWindows = validated
        }
    }

    /// Validates and normalizes edit windows (sorted, unique weekdays).
    public static func validated(_ windows: [EditWindow]) throws -> [EditWindow] {
        guard windows.count <= maximumEditWindows else {
            throw DaemonFailure(.limitReached, "Too many edit windows (maximum \(maximumEditWindows)).")
        }
        return try windows.map { window in
            let weekdays = Array(Set(window.weekdays)).sorted()
            guard !weekdays.isEmpty else {
                throw DaemonFailure(.invalidInput, "Every edit window needs at least one day.")
            }
            guard weekdays.allSatisfy({ (1...7).contains($0) }) else {
                throw DaemonFailure(.invalidInput, "Invalid weekday in edit window.")
            }
            let range = 0..<EditWindow.minutesPerDay
            guard range.contains(window.startMinute), range.contains(window.endMinute) else {
                throw DaemonFailure(.invalidInput, "Invalid time in edit window.")
            }
            var normalized = window
            normalized.weekdays = weekdays
            return normalized
        }
    }

    private func normalize(_ input: String) throws -> String {
        do {
            return try DomainNormalizer.normalize(input)
        } catch let failure as DomainNormalizer.Failure {
            throw DaemonFailure(.invalidInput, failure.errorDescription ?? "Invalid domain.")
        }
    }

    private func requireEditAccess(_ state: BlockerState, at date: Date, action: String) throws {
        let access = editAccess(for: state, at: date)
        guard !access.allowsEditing else { return }
        throw DaemonFailure(.editingLocked, "Sites can only be \(action) during an edit window.")
    }

    private func requireAdministrator(_ check: AdministratorCheck, reason: String) throws {
        switch check {
        case .granted:
            return
        case .missing:
            throw DaemonFailure(.authorizationRequired, "An administrator password is required to \(reason).")
        case .denied:
            throw DaemonFailure(.authorizationDenied, "Administrator authorization was not granted.")
        }
    }
}
