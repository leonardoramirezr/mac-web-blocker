import Darwin
import Foundation
import WebBlockerCore

/// Small command line front end that talks to the running daemon.
enum CommandLineClient {
    static let usage = """
    WebBlocker helper \(WebBlockerVersion.current)

    Usage: \(WebBlockerIdentifiers.daemonLabel) <command> [arguments] [--socket PATH]

    Commands:
      status                 Show whether blocking is on, the block list and the edit windows
      add <domain-or-url>…   Add sites to the block list (always allowed)
      remove <domain>        Remove a site (only during an edit window)
      activate               Turn blocking on
      deactivate             Turn blocking off (requires root: run it with sudo)
      events                 Show recent attempts to open blocked sites

    Administration (run with sudo):
      install [--app PATH] [--no-agent]   Install and start the helper
      uninstall [--purge]                 Stop and remove the helper and its /etc/hosts entries

    Used by launchd:
      run [options]          Run the helper in the foreground

    \(DaemonConfiguration.usage)
    """

    static func printUsage() {
        print(usage)
    }

    static func run(command: String, arguments: [String]) -> Int32 {
        var socketPath = DaemonClient.defaultSocketPath
        var positional: [String] = []
        var iterator = arguments.makeIterator()
        while let argument = iterator.next() {
            if argument == "--socket", let value = iterator.next() {
                socketPath = value
            } else {
                positional.append(argument)
            }
        }
        let client = DaemonClient(socketPath: socketPath)

        do {
            switch command {
            case "status":
                printStatus(try client.status())
            case "add":
                guard !positional.isEmpty else { return fail("Usage: add <domain-or-url>…") }
                var status: DaemonStatus?
                for input in positional {
                    status = try client.perform(.addSite(input: input))
                }
                if let status { printStatus(status) }
            case "remove":
                guard let input = positional.first else { return fail("Usage: remove <domain>") }
                let domain = try DomainNormalizer.normalize(input)
                let status = try client.status()
                guard let site = status.sites.first(where: { $0.domain == domain }) else {
                    return fail("\(domain) is not on the block list.")
                }
                printStatus(try client.perform(.removeSite(id: site.id)))
            case "activate":
                printStatus(try client.perform(.activate))
            case "deactivate":
                printStatus(try client.perform(.deactivate(authorization: nil)))
            case "events":
                let events = try client.events(after: 0)
                if events.isEmpty { print("No blocked attempts since the helper started.") }
                for event in events {
                    let site = event.matchedDomain.map { " (\($0))" } ?? ""
                    print("\(format(event.date))  \(event.channel.rawValue.uppercased())  \(event.host)\(site)")
                }
            default:
                return fail("Unknown command \(command).\n\n\(usage)")
            }
            return 0
        } catch {
            return fail(error.localizedDescription)
        }
    }

    private static func fail(_ message: String) -> Int32 {
        FileHandle.standardError.write(Data("error: \(message)\n".utf8))
        return 1
    }

    private static func format(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }

    static func printStatus(_ status: DaemonStatus) {
        print("WebBlocker helper \(status.daemonVersion) (protocol \(status.protocolVersion))")
        if status.isActive {
            print("Blocking:      ON" + (status.activatedAt.map { " since \(format($0))" } ?? ""))
        } else {
            print("Blocking:      off")
        }
        switch status.editAccess {
        case .unrestricted:
            print("Editing:       allowed (no edit windows configured)")
        case .open(let until):
            print("Editing:       allowed until \(format(until))")
        case .locked(let next):
            print("Editing:       locked" + (next.map { ", next edit window \(format($0))" } ?? ""))
        }
        let enforcement = status.enforcement
        var health = enforcement.hostsFileInSync ? "hosts file in sync" : "hosts file NOT in sync"
        if let address = enforcement.blockAddress {
            health += ", block address \(address)"
            health += ", http \(enforcement.httpListenerRunning ? "up" : "down"), https \(enforcement.httpsListenerRunning ? "up" : "down")"
            if let quicBlocked = enforcement.quicBlocked {
                health += ", QUIC \(quicBlocked ? "blocked" : "NOT blocked")"
            }
        }
        print("Enforcement:   \(health)")
        if let error = enforcement.lastError {
            print("Last error:    \(error)")
        }
        if let error = enforcement.quicError {
            print("QUIC error:    \(error)")
        }
        print("Sites (\(status.sites.count)):")
        for site in status.sites {
            print("  - \(site.domain)")
        }
        print("Edit windows (\(status.editWindows.count)):")
        let symbols = EditSchedule.makeCalendar().shortWeekdaySymbols
        for window in status.editWindows {
            let days = window.weekdays.map { symbols[$0 - 1] }.joined(separator: " ")
            let start = String(format: "%02d:%02d", window.startMinute / 60, window.startMinute % 60)
            let end = String(format: "%02d:%02d", window.endMinute / 60, window.endMinute % 60)
            print("  - \(days) \(start)-\(end)\(window.endsNextDay ? " (next day)" : "")")
        }
    }
}
