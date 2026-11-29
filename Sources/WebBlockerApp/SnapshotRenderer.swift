import AppKit
import WebBlockerCore
import SwiftUI

/// Renders the main screens with sample data into PNG files:
/// `WebBlocker --snapshot <directory>`. Useful to review the UI without
/// installing the helper.
@MainActor
enum SnapshotRenderer {
    static func run(outputDirectory: URL) -> Int32 {
        NSApplication.shared.setActivationPolicy(.prohibited)
        do {
            try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        } catch {
            FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
            return 1
        }

        let now = Date()
        let calendar = Calendar.current
        let nextSaturday = calendar.nextDate(after: now, matching: DateComponents(hour: 10, minute: 0, weekday: 7), matchingPolicy: .nextTime) ?? now
        let windows = [
            EditWindow(weekdays: [1, 7], startMinute: 10 * 60, endMinute: 11 * 60),
            EditWindow(weekdays: [2, 3, 4, 5, 6], startMinute: 21 * 60, endMinute: 21 * 60 + 30),
        ]
        let sites = ["youtube.com", "reddit.com", "x.com", "instagram.com", "news.ycombinator.com"]

        let locked = sampleStatus(active: true, sites: sites, windows: windows, access: .locked(nextOpening: nextSaturday), now: now)
        let open = sampleStatus(active: true, sites: sites, windows: windows, access: .open(until: now.addingTimeInterval(25 * 60)), now: now)
        let inactive = sampleStatus(active: false, sites: Array(sites.prefix(2)), windows: [], access: .unrestricted, now: now)

        let scenarios: [(name: String, view: AnyView, size: CGSize)] = [
            ("dashboard-locked", AnyView(MainView(model: .preview(status: locked, helperState: .running))), CGSize(width: 600, height: 880)),
            ("dashboard-open", AnyView(MainView(model: .preview(status: open, helperState: .running))), CGSize(width: 600, height: 880)),
            ("dashboard-inactive", AnyView(MainView(model: .preview(status: inactive, helperState: .running))), CGSize(width: 600, height: 760)),
            ("setup", AnyView(MainView(model: .preview(status: nil, helperState: .notInstalled))), CGSize(width: 600, height: 720)),
            ("unreachable", AnyView(MainView(model: .preview(status: nil, helperState: .unreachable("The WebBlocker helper is not running (Connection refused).")))), CGSize(width: 600, height: 480)),
            ("schedule-editor", AnyView(ScheduleEditorView(windows: windows, requiresAdministrator: true) { _ in true }), CGSize(width: 580, height: 540)),
            ("block-alert", AnyView(BlockAlertView(site: "youtube.com").padding(20)), CGSize(width: 420, height: 130)),
        ]

        for (appearanceName, appearance) in [("light", NSAppearance.Name.aqua), ("dark", NSAppearance.Name.darkAqua)] {
            for scenario in scenarios {
                let url = outputDirectory.appendingPathComponent("\(scenario.name)-\(appearanceName).png")
                render(scenario.view, size: scenario.size, appearance: NSAppearance(named: appearance), to: url)
                print(url.path)
            }
        }
        return 0
    }

    private static func sampleStatus(active: Bool, sites: [String], windows: [EditWindow], access: EditAccess, now: Date) -> DaemonStatus {
        DaemonStatus(
            instanceID: UUID(),
            serverTime: now,
            isActive: active,
            activatedAt: active ? now.addingTimeInterval(-2 * 3600) : nil,
            sites: sites.enumerated().map { index, domain in
                BlockedSite(domain: domain, addedAt: now.addingTimeInterval(Double(-86_400 * (sites.count - index))))
            },
            editWindows: windows,
            editAccess: access,
            lastEventID: 0,
            enforcement: EnforcementStatus(
                hostsFileInSync: true,
                blockAddress: active ? BlockNetwork.loopbackAliasIPv4 : nil,
                httpListenerRunning: active,
                httpsListenerRunning: active
            ),
            helperDigest: nil
        )
    }

    private static func render(_ view: AnyView, size: CGSize, appearance: NSAppearance?, to url: URL) {
        // Offscreen rendering skips the window background, so draw it explicitly.
        let hostingView = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        hostingView.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: hostingView.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.appearance = appearance
        window.contentView = hostingView
        hostingView.layoutSubtreeIfNeeded()
        // Give SwiftUI a few run loop turns to lay out and draw.
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        hostingView.layoutSubtreeIfNeeded()
        guard let representation = hostingView.bitmapImageRepForCachingDisplay(in: hostingView.bounds) else { return }
        hostingView.cacheDisplay(in: hostingView.bounds, to: representation)
        if let data = representation.representation(using: .png, properties: [:]) {
            try? data.write(to: url)
        }
        window.close()
    }
}
