import Darwin
import Foundation
import WebBlockerCore

signal(SIGPIPE, SIG_IGN)
setvbuf(stdout, nil, _IOLBF, 0)

enum DaemonRunner {
    static func run(arguments: [String]) throws -> Never {
        let configuration = try DaemonConfiguration.parse(arguments)
        guard geteuid() == 0 || configuration.isDevelopment else {
            throw DaemonError("The helper must run as root. For development, override --socket, --state-dir and --hosts-file.")
        }
        WBLog.mirrorsToStandardError = true
        trimLogIfNeeded()

        let daemon = try Daemon(configuration: configuration)
        try daemon.start()
        withExtendedLifetime(daemon) {
            dispatchMain()
        }
    }

    /// launchd appends stdout/stderr to daemon.log; keep it from growing forever.
    private static func trimLogIfNeeded() {
        var info = stat()
        guard fstat(STDERR_FILENO, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_size > 5 * 1024 * 1024 else {
            return
        }
        _ = ftruncate(STDERR_FILENO, 0)
    }
}

let arguments = Array(CommandLine.arguments.dropFirst())
let command = arguments.first ?? "run"

do {
    switch command {
    case "run":
        try DaemonRunner.run(arguments: Array(arguments.dropFirst()))
    case "install":
        try Installer.install(arguments: Array(arguments.dropFirst()))
    case "uninstall":
        try Installer.uninstall(arguments: Array(arguments.dropFirst()))
    case "version", "--version":
        print(WebBlockerVersion.current)
    case "help", "--help", "-h":
        CommandLineClient.printUsage()
    default:
        if command.hasPrefix("--") {
            try DaemonRunner.run(arguments: arguments)
        }
        exit(CommandLineClient.run(command: command, arguments: Array(arguments.dropFirst())))
    }
} catch {
    FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
    exit(1)
}
