// swift-tools-version:6.0
import PackageDescription

// WebBlocker is built entirely with the Swift toolchain that ships with the
// Xcode Command Line Tools (`swift build`). No Xcode project is required.
let package = Package(
    name: "WebBlocker",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "WebBlocker", targets: ["WebBlockerApp"]),
        .executable(name: "webblockerd", targets: ["WebBlockerDaemon"]),
        .library(name: "WebBlockerCore", targets: ["WebBlockerCore"]),
    ],
    targets: [
        // Shared, mostly pure logic: models, rules, IPC protocol, parsers.
        .target(name: "WebBlockerCore"),
        // Privileged LaunchDaemon (runs as root). Also contains the installer
        // and a small command line client.
        .executableTarget(
            name: "WebBlockerDaemon",
            dependencies: ["WebBlockerCore"]
        ),
        // Menu bar application (runs as the logged-in user).
        .executableTarget(
            name: "WebBlockerApp",
            dependencies: ["WebBlockerCore"]
        ),
        .testTarget(
            name: "WebBlockerCoreTests",
            dependencies: ["WebBlockerCore"]
        ),
    ],
    swiftLanguageModes: [.v5]
)
