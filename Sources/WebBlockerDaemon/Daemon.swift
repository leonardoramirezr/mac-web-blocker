import Darwin
import Foundation
import WebBlockerCore

/// The privileged blocking service.
///
/// All state lives on `queue`. IPC handlers call in with `queue.sync`, block
/// page listeners report attempts with `queue.async`, and a timer re-applies
/// the hosts file regularly so manual edits are reverted.
final class Daemon {
    private let configuration: DaemonConfiguration
    private let queue = DispatchQueue(label: "com.webblocker.daemon.state")
    private let dnsQueue = DispatchQueue(label: "com.webblocker.daemon.dns")
    private let log = WBLog(category: "daemon")
    private let instanceID = UUID()
    private let helperDigest = Bundle.main.executablePath.flatMap(FileDigest.sha256(ofFileAt:))

    private let store: StateStore
    private let hosts: HostsEnforcer
    private let alias: LoopbackAlias?
    private let verifier = AdminAuthorizationVerifier()
    /// `nil` without root privileges (development) or when turned off.
    private let quicFilter: QUICFilter?
    private var isQUICFilterReleased = false
    private var servers: BlockPageServers!
    private var ipc: IPCServer!

    private var state: BlockerState
    private var enforcement = EnforcementStatus()
    private var events: [BlockEvent] = []
    private var lastEventID = 0
    private var lastEventDates: [String: Date] = [:]
    private var lastLoggedHostsError: String?
    private var timer: DispatchSourceTimer?
    private var signalSources: [DispatchSourceSignal] = []
    private var ticks = 0

    private static let maximumEvents = 200
    /// Browsers open several connections per page load; report each site at most this often.
    private static let eventCoalescingInterval: TimeInterval = 10

    init(configuration: DaemonConfiguration) throws {
        self.configuration = configuration
        store = StateStore(directory: configuration.stateDirectory)
        hosts = HostsEnforcer(path: configuration.hostsFile)
        alias = configuration.fixedBlockAddress == nil ? LoopbackAlias(address: BlockNetwork.loopbackAliasIPv4) : nil
        quicFilter = configuration.blocksQUIC && !configuration.isDevelopment && geteuid() == 0 ? QUICFilter() : nil
        try store.prepareDirectory()
        state = store.load()

        servers = BlockPageServers(httpPort: configuration.httpPort, httpsPort: configuration.httpsPort) { [weak self] host, channel in
            self?.recordBlockedAccess(host: host, channel: channel)
        }
        ipc = IPCServer { [weak self] request, peer in
            guard let self else { return .failure(DaemonFailure(.internalError, "The helper is shutting down.")) }
            return self.handle(request, peer: peer)
        }
    }

    func start() throws {
        if geteuid() == 0 {
            do {
                try verifier.ensureRightDefinition()
            } catch {
                log.error(error.localizedDescription)
            }
        }
        try ipc.start(path: configuration.socketPath)
        queue.sync { enforce() }

        let timer = DispatchSource.makeTimerSource(queue: queue)
        let interval = configuration.enforcementInterval
        timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .seconds(1))
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
        self.timer = timer

        installSignalHandlers()
        log.info("WebBlocker helper \(WebBlockerVersion.current) started (pid \(getpid()), active: \(state.isActive), sites: \(state.sites.count), socket: \(configuration.socketPath)).")
        DarwinNotify.post(WebBlockerIdentifiers.stateChangedNotification)
    }

    // MARK: - Requests

    func handle(_ request: DaemonRequest, peer: PeerCredentials) -> DaemonResponse {
        queue.sync {
            // Pick up time zone changes made while the daemon is running.
            NSTimeZone.resetSystemTimeZone()
            let now = Date()
            switch request {
            case .status:
                return .status(makeStatus(at: now))
            case .events(let after):
                return .events(events.filter { $0.id > after })
            case .addSite(let input):
                return mutate(.addSite(input: input), authorization: nil, peer: peer, at: now)
            case .updateSite(let id, let input):
                return mutate(.updateSite(id: id, input: input), authorization: nil, peer: peer, at: now)
            case .removeSite(let id):
                return mutate(.removeSite(id: id), authorization: nil, peer: peer, at: now)
            case .activate:
                return mutate(.activate, authorization: nil, peer: peer, at: now)
            case .deactivate(let authorization):
                return mutate(.deactivate, authorization: authorization, peer: peer, at: now)
            case .setEditWindows(let windows, let authorization):
                return mutate(.setEditWindows(windows), authorization: authorization, peer: peer, at: now)
            }
        }
    }

    private func mutate(_ mutation: BlockerMutation, authorization: Data?, peer: PeerCredentials, at now: Date) -> DaemonResponse {
        dispatchPrecondition(condition: .onQueue(queue))
        let policy = BlockerPolicy(calendar: EditSchedule.makeCalendar())
        var updated = state
        do {
            try policy.apply(mutation, to: &updated, at: now) {
                // `sudo` command line clients are trusted as administrators.
                if peer.isRoot { return .granted }
                guard let authorization else { return .missing }
                return verifier.verify(authorization) ? .granted : .denied
            }
        } catch let failure as DaemonFailure {
            log.info("Rejected \(Self.describe(mutation)) from uid \(peer.uid): \(failure.message)")
            return .failure(failure)
        } catch {
            return .failure(DaemonFailure(.internalError, error.localizedDescription))
        }

        if updated != state {
            do {
                try store.save(updated)
            } catch {
                log.error("Could not save state: \(error.localizedDescription)")
                return .failure(DaemonFailure(.internalError, "Could not save the block list: \(error.localizedDescription)"))
            }
            state = updated
            log.info("Applied \(Self.describe(mutation)) from uid \(peer.uid).")
            enforce()
            DarwinNotify.post(WebBlockerIdentifiers.stateChangedNotification)
        }
        return .status(makeStatus(at: now))
    }

    private func makeStatus(at now: Date) -> DaemonStatus {
        let policy = BlockerPolicy(calendar: EditSchedule.makeCalendar())
        return DaemonStatus(
            instanceID: instanceID,
            serverTime: now,
            isActive: state.isActive,
            activatedAt: state.activatedAt,
            sites: state.sites,
            editWindows: state.editWindows,
            editAccess: policy.editAccess(for: state, at: now),
            lastEventID: lastEventID,
            enforcement: enforcement,
            helperDigest: helperDigest
        )
    }

    private static func describe(_ mutation: BlockerMutation) -> String {
        // Escape user input so it cannot forge log lines.
        func quoted(_ input: String) -> String {
            String(input.prefix(200).unicodeScalars.map { $0.escaped(asASCII: true) }.joined())
        }
        switch mutation {
        case .addSite(let input): return "add site \"\(quoted(input))\""
        case .updateSite(let id, let input): return "update site \(id) to \"\(quoted(input))\""
        case .removeSite(let id): return "remove site \(id)"
        case .activate: return "activate"
        case .deactivate: return "deactivate"
        case .setEditWindows(let windows): return "set \(windows.count) edit window(s)"
        }
    }

    // MARK: - Enforcement

    private func tick() {
        ticks += 1
        enforce()
        // The authorization right could be removed or replaced; repair it once a minute.
        if geteuid() == 0, ticks % max(1, Int(60 / configuration.enforcementInterval)) == 0 {
            try? verifier.ensureRightDefinition()
        }
    }

    /// Makes the system match `state`: hosts entries, loopback alias and block page listeners.
    private func enforce() {
        dispatchPrecondition(condition: .onQueue(queue))
        let domains = state.isActive ? state.sites.map(\.domain) : []

        var address = configuration.fixedBlockAddress ?? BlockNetwork.loopbackAliasIPv4
        if state.isActive {
            if let alias {
                address = alias.ensure() ? alias.address : BlockNetwork.fallbackIPv4
            }
            servers.updateDomains(domains)
            servers.ensureRunning(address: address)
        } else {
            servers.stop()
        }
        enforceQUICFilter()

        do {
            let changed = try hosts.apply(domains: domains, ipv4: address, ipv6: configuration.ipv6)
            enforcement.hostsFileInSync = true
            enforcement.lastError = nil
            lastLoggedHostsError = nil
            if changed {
                log.info("Updated \(hosts.path): \(domains.count) blocked domain(s), active: \(state.isActive).")
                flushDNSCache()
            }
        } catch {
            let message = "Could not update \(hosts.path): \(error.localizedDescription)"
            enforcement.hostsFileInSync = false
            enforcement.lastError = message
            if message != lastLoggedHostsError {
                lastLoggedHostsError = message
                log.error(message)
            }
        }
        enforcement.blockAddress = state.isActive ? address : nil
        enforcement.httpListenerRunning = servers.isHTTPRunning
        enforcement.httpsListenerRunning = servers.isHTTPSRunning
    }

    /// Blocks QUIC while blocking is on: it lets browsers reach blocked sites
    /// through connections to other hosts, without looking at /etc/hosts.
    private func enforceQUICFilter() {
        guard let quicFilter else { return }
        if state.isActive {
            let error = quicFilter.ensure()
            enforcement.quicBlocked = error == nil
            enforcement.quicError = error
            isQUICFilterReleased = false
        } else {
            if !isQUICFilterReleased {
                quicFilter.disable()
                isQUICFilterReleased = true
            }
            enforcement.quicBlocked = nil
            enforcement.quicError = nil
        }
    }

    private func flushDNSCache() {
        guard configuration.flushesDNSCache else { return }
        dnsQueue.async {
            DNSCache.flush()
        }
    }

    // MARK: - Block events

    private func recordBlockedAccess(host: String, channel: BlockEvent.Channel) {
        queue.async { [self] in
            guard state.isActive else { return }
            var normalized = host.lowercased()
            while normalized.hasSuffix(".") { normalized.removeLast() }
            guard !normalized.isEmpty else { return }

            let matched = BlockMatcher.matchingDomain(for: normalized, in: state.sites.map(\.domain))
            let key = matched ?? normalized
            let now = Date()
            if let last = lastEventDates[key], now.timeIntervalSince(last) < Self.eventCoalescingInterval {
                return
            }
            lastEventDates[key] = now
            if lastEventDates.count > 500 {
                lastEventDates = lastEventDates.filter { now.timeIntervalSince($0.value) < Self.eventCoalescingInterval }
            }

            lastEventID += 1
            events.append(BlockEvent(id: lastEventID, host: normalized, matchedDomain: matched, channel: channel, date: now))
            if events.count > Self.maximumEvents {
                events.removeFirst(events.count - Self.maximumEvents)
            }
            log.info("Blocked \(channel.rawValue) access to \(normalized).")
            DarwinNotify.post(WebBlockerIdentifiers.blockEventNotification)
        }
    }

    // MARK: - Signals

    private func installSignalHandlers() {
        for signalNumber in [SIGTERM, SIGINT] {
            signal(signalNumber, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: queue)
            source.setEventHandler { [log] in
                // Blocking state is persisted and the hosts file is left untouched,
                // so the block stays in place until the helper starts again.
                log.info("Received signal \(signalNumber); exiting.")
                exit(0)
            }
            source.resume()
            signalSources.append(source)
        }
    }
}
