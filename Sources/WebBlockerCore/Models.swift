import Foundation

/// A domain on the block list.
public struct BlockedSite: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    /// Normalized domain, e.g. `youtube.com`.
    public var domain: String
    public var addedAt: Date

    public init(id: UUID = UUID(), domain: String, addedAt: Date) {
        self.id = id
        self.domain = domain
        self.addedAt = addedAt
    }
}

/// A weekly time slot during which sites may be edited or removed.
public struct EditWindow: Codable, Hashable, Identifiable, Sendable {
    public static let minutesPerDay = 24 * 60

    public var id: UUID
    /// Gregorian weekday numbers: 1 = Sunday … 7 = Saturday. The window starts on these days.
    public var weekdays: [Int]
    /// Minutes after midnight, `0..<1440`.
    public var startMinute: Int
    /// Minutes after midnight, `0..<1440`. A value less than or equal to
    /// `startMinute` means the window ends on the following day.
    public var endMinute: Int

    public init(id: UUID = UUID(), weekdays: [Int], startMinute: Int, endMinute: Int) {
        self.id = id
        self.weekdays = weekdays
        self.startMinute = startMinute
        self.endMinute = endMinute
    }

    /// Length of the window in minutes. Equal start and end times mean 24 hours.
    public var durationMinutes: Int {
        let difference = (endMinute - startMinute + Self.minutesPerDay) % Self.minutesPerDay
        return difference == 0 ? Self.minutesPerDay : difference
    }

    /// Whether the window finishes on the day after it starts.
    public var endsNextDay: Bool { endMinute <= startMinute }
}

/// Everything the daemon persists.
public struct BlockerState: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var isActive: Bool
    public var activatedAt: Date?
    public var sites: [BlockedSite]
    public var editWindows: [EditWindow]

    public init(
        schemaVersion: Int = BlockerState.currentSchemaVersion,
        isActive: Bool = false,
        activatedAt: Date? = nil,
        sites: [BlockedSite] = [],
        editWindows: [EditWindow] = []
    ) {
        self.schemaVersion = schemaVersion
        self.isActive = isActive
        self.activatedAt = activatedAt
        self.sites = sites
        self.editWindows = editWindows
    }
}

/// Whether sites (and edit windows) can currently be changed.
public enum EditAccess: Codable, Hashable, Sendable {
    /// No edit windows are configured, so the list can be edited at any time.
    case unrestricted
    /// An edit window is open.
    case open(until: Date)
    /// Outside of every edit window.
    case locked(nextOpening: Date?)

    public var allowsEditing: Bool {
        if case .locked = self { return false }
        return true
    }
}

/// An attempt to open a blocked site, observed by the block page servers.
public struct BlockEvent: Codable, Hashable, Identifiable, Sendable {
    public enum Channel: String, Codable, Sendable {
        case http
        case https
    }

    public var id: Int
    /// Host name requested by the browser (HTTP `Host` header or TLS SNI).
    public var host: String
    /// Block list entry that matched `host`, if any.
    public var matchedDomain: String?
    public var channel: Channel
    public var date: Date

    public init(id: Int, host: String, matchedDomain: String?, channel: Channel, date: Date) {
        self.id = id
        self.host = host
        self.matchedDomain = matchedDomain
        self.channel = channel
        self.date = date
    }
}

/// Health of the enforcement mechanisms.
public struct EnforcementStatus: Codable, Equatable, Sendable {
    public var hostsFileInSync: Bool
    public var lastError: String?
    public var blockAddress: String?
    public var httpListenerRunning: Bool
    public var httpsListenerRunning: Bool
    /// Whether QUIC is blocked. `nil` when the helper does not manage the filter
    /// (blocking is off, development mode, or an older helper).
    public var quicBlocked: Bool?
    public var quicError: String?

    public init(
        hostsFileInSync: Bool = false,
        lastError: String? = nil,
        blockAddress: String? = nil,
        httpListenerRunning: Bool = false,
        httpsListenerRunning: Bool = false,
        quicBlocked: Bool? = nil,
        quicError: String? = nil
    ) {
        self.hostsFileInSync = hostsFileInSync
        self.lastError = lastError
        self.blockAddress = blockAddress
        self.httpListenerRunning = httpListenerRunning
        self.httpsListenerRunning = httpsListenerRunning
        self.quicBlocked = quicBlocked
        self.quicError = quicError
    }
}

/// Snapshot of the daemon state sent to clients.
public struct DaemonStatus: Codable, Equatable, Sendable {
    public var protocolVersion: Int
    public var daemonVersion: String
    /// Changes every time the daemon process starts. Event ids restart with it.
    public var instanceID: UUID
    public var serverTime: Date
    public var isActive: Bool
    public var activatedAt: Date?
    public var sites: [BlockedSite]
    public var editWindows: [EditWindow]
    public var editAccess: EditAccess
    public var lastEventID: Int
    public var enforcement: EnforcementStatus
    /// SHA-256 of the running helper executable, used by the app to detect an outdated helper.
    public var helperDigest: String?

    public init(
        protocolVersion: Int = WebBlockerVersion.protocolVersion,
        daemonVersion: String = WebBlockerVersion.current,
        instanceID: UUID,
        serverTime: Date,
        isActive: Bool,
        activatedAt: Date?,
        sites: [BlockedSite],
        editWindows: [EditWindow],
        editAccess: EditAccess,
        lastEventID: Int,
        enforcement: EnforcementStatus,
        helperDigest: String? = nil
    ) {
        self.protocolVersion = protocolVersion
        self.daemonVersion = daemonVersion
        self.instanceID = instanceID
        self.serverTime = serverTime
        self.isActive = isActive
        self.activatedAt = activatedAt
        self.sites = sites
        self.editWindows = editWindows
        self.editAccess = editAccess
        self.lastEventID = lastEventID
        self.enforcement = enforcement
        self.helperDigest = helperDigest
    }
}
