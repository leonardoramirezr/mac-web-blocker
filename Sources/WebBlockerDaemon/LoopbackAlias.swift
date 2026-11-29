import Darwin
import Foundation
import WebBlockerCore

/// Manages an extra IPv4 address on the loopback interface (lo0).
final class LoopbackAlias {
    let address: String
    private let log = WBLog(category: "network")
    private var lastFailure: String?

    init(address: String) {
        self.address = address
    }

    func isConfigured() -> Bool {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return false }
        defer { freeifaddrs(list) }

        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            cursor = entry.pointee.ifa_next
            guard let socketAddress = entry.pointee.ifa_addr,
                  socketAddress.pointee.sa_family == sa_family_t(AF_INET),
                  String(cString: entry.pointee.ifa_name) == "lo0" else { continue }
            var inetAddress = socketAddress.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            guard inet_ntop(AF_INET, &inetAddress, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil else { continue }
            if String(cString: buffer) == address {
                return true
            }
        }
        return false
    }

    /// Adds the alias if needed. Returns whether it is configured afterwards.
    func ensure() -> Bool {
        if isConfigured() { return true }
        do {
            let result = try ProcessRunner.run("/sbin/ifconfig", ["lo0", "alias", address, "up"])
            if !result.succeeded {
                report("ifconfig lo0 alias \(address) failed: \(result.output)")
            }
        } catch {
            report("Could not run ifconfig: \(error.localizedDescription)")
        }
        let configured = isConfigured()
        if configured {
            log.info("Configured loopback alias \(address).")
            lastFailure = nil
        }
        return configured
    }

    func remove() {
        guard isConfigured() else { return }
        _ = try? ProcessRunner.run("/sbin/ifconfig", ["lo0", "-alias", address])
    }

    private func report(_ message: String) {
        guard message != lastFailure else { return }
        lastFailure = message
        log.warning(message)
    }
}
