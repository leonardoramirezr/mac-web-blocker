import Foundation
import WebBlockerCore

/// Runtime configuration of the daemon. The defaults are the production paths;
/// the overrides exist so the daemon can be exercised without root privileges.
struct DaemonConfiguration {
    var socketPath = WebBlockerPaths.socket
    var stateDirectory = WebBlockerPaths.stateDirectory
    var hostsFile = WebBlockerPaths.hostsFile
    /// When set, blocked names always resolve to this address and the loopback alias is not managed.
    var fixedBlockAddress: String?
    var ipv6: String? = BlockNetwork.ipv6
    var httpPort = BlockNetwork.httpPort
    var httpsPort = BlockNetwork.httpsPort
    var flushesDNSCache = true
    var blocksQUIC = true
    var enforcementInterval: TimeInterval = 10

    /// True when any production path was overridden.
    var isDevelopment: Bool {
        socketPath != WebBlockerPaths.socket
            || stateDirectory != WebBlockerPaths.stateDirectory
            || hostsFile != WebBlockerPaths.hostsFile
    }

    static let usage = """
    Options for `run`:
      --socket PATH            Unix socket to listen on (default \(WebBlockerPaths.socket))
      --state-dir PATH         Directory for state.json (default \(WebBlockerPaths.stateDirectory))
      --hosts-file PATH        Hosts file to manage (default \(WebBlockerPaths.hostsFile))
      --block-address IPV4     Address blocked names resolve to (disables the loopback alias)
      --http-port N            Port of the HTTP block page (default 80)
      --https-port N           Port of the HTTPS listener (default 443)
      --no-ipv6                Do not write IPv6 entries
      --no-quic-filter         Do not block QUIC (UDP port 443) with pf
      --no-dns-flush           Do not flush the DNS cache after changes
      --interval SECONDS       Enforcement interval (default 10)
    """

    static func parse(_ arguments: [String]) throws -> DaemonConfiguration {
        var configuration = DaemonConfiguration()
        var iterator = arguments.makeIterator()

        func value(for option: String) throws -> String {
            guard let value = iterator.next(), !value.hasPrefix("--") else {
                throw DaemonError("Missing value for \(option).")
            }
            return value
        }

        func port(for option: String) throws -> UInt16 {
            let text = try value(for: option)
            guard let port = UInt16(text), port > 0 else { throw DaemonError("Invalid port for \(option): \(text)") }
            return port
        }

        while let argument = iterator.next() {
            switch argument {
            case "--socket":
                configuration.socketPath = try value(for: argument)
            case "--state-dir":
                configuration.stateDirectory = try value(for: argument)
            case "--hosts-file":
                configuration.hostsFile = try value(for: argument)
            case "--block-address":
                let address = try value(for: argument)
                guard (try? SocketIO.ipv4Address(address, port: 0)) != nil else {
                    throw DaemonError("Invalid IPv4 address: \(address)")
                }
                configuration.fixedBlockAddress = address
            case "--http-port":
                configuration.httpPort = try port(for: argument)
            case "--https-port":
                configuration.httpsPort = try port(for: argument)
            case "--no-ipv6":
                configuration.ipv6 = nil
            case "--no-dns-flush":
                configuration.flushesDNSCache = false
            case "--no-quic-filter":
                configuration.blocksQUIC = false
            case "--interval":
                let text = try value(for: argument)
                guard let seconds = TimeInterval(text), seconds >= 1 else {
                    throw DaemonError("Invalid interval: \(text)")
                }
                configuration.enforcementInterval = seconds
            default:
                throw DaemonError("Unknown option \(argument).\n\(usage)")
            }
        }
        return configuration
    }
}
