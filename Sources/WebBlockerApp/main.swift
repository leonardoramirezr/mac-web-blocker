import AppKit
import Foundation

let arguments = CommandLine.arguments

if let index = arguments.firstIndex(of: "--snapshot"), index + 1 < arguments.count {
    let directory = URL(fileURLWithPath: arguments[index + 1])
    let status = MainActor.assumeIsolated { SnapshotRenderer.run(outputDirectory: directory) }
    exit(status)
}

MainActor.assumeIsolated {
    let application = NSApplication.shared
    let delegate = AppDelegate()
    application.delegate = delegate
    application.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) {
        application.run()
    }
}
