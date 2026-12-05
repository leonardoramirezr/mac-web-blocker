import Foundation

/// Identifiers shared by the app, the daemon and the installer.
///
/// If you fork the project, change the reverse-DNS prefix here and in
/// `Resources/Info.plist`.
public enum WebBlockerIdentifiers {
    public static let appName = "WebBlocker"
    public static let appBundleIdentifier = "com.webblocker.WebBlocker"
    public static let daemonLabel = "com.webblocker.daemon"
    public static let agentLabel = "com.webblocker.agent"
    /// Authorization right that requires an administrator password.
    public static let authorizationRight = "com.webblocker.admin"
    public static let logSubsystem = "com.webblocker"
    /// Darwin (notify(3)) notification posted by the daemon whenever its state changes.
    public static let stateChangedNotification = "com.webblocker.daemon.state-changed"
    /// Darwin (notify(3)) notification posted by the daemon when a blocked site is accessed.
    public static let blockEventNotification = "com.webblocker.daemon.block-event"
    /// Distributed notification used to ask a running app instance to show its window.
    public static let showWindowNotification = "com.webblocker.app.show-window"
}

public enum WebBlockerVersion {
    /// Keep in sync with `CFBundleShortVersionString` in `Resources/Info.plist`.
    public static let current = "1.0.0"
    /// Bumped whenever the IPC protocol changes in an incompatible way.
    public static let protocolVersion = 1
}

public enum WebBlockerPaths {
    public static let helperExecutable = "/Library/PrivilegedHelperTools/\(WebBlockerIdentifiers.daemonLabel)"
    public static let daemonPlist = "/Library/LaunchDaemons/\(WebBlockerIdentifiers.daemonLabel).plist"
    public static let agentPlist = "/Library/LaunchAgents/\(WebBlockerIdentifiers.agentLabel).plist"
    public static let stateDirectory = "/Library/Application Support/WebBlocker"
    public static let logDirectory = "/Library/Logs/WebBlocker"
    public static let daemonLog = logDirectory + "/daemon.log"
    public static let socket = "/var/run/\(WebBlockerIdentifiers.daemonLabel).sock"
    public static let hostsFile = "/private/etc/hosts"
    /// Location of the helper binary inside `WebBlocker.app`.
    public static let embeddedHelperRelativePath = "Contents/Resources/Helper/\(WebBlockerIdentifiers.daemonLabel)"
    /// Location of the app executable inside `WebBlocker.app`.
    public static let appExecutableRelativePath = "Contents/MacOS/WebBlocker"
}

public enum BlockNetwork {
    /// Dedicated loopback address that blocked host names resolve to. Using an
    /// alias (instead of 127.0.0.1) keeps the block page servers from colliding
    /// with local development servers listening on ports 80/443.
    public static let loopbackAliasIPv4 = "127.0.0.234"
    /// Used when the loopback alias cannot be configured.
    public static let fallbackIPv4 = "127.0.0.1"
    /// IPv6 target for blocked host names. Unless another program listens on
    /// ports 80/443 of all addresses (`::`), nothing answers there, so browsers
    /// fail fast and fall back to the IPv4 block page servers.
    public static let ipv6 = "::1"
    public static let httpPort: UInt16 = 80
    public static let httpsPort: UInt16 = 443
}
