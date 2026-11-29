import AppKit
import WebBlockerCore
import SwiftUI

/// Floating notice shown when a blocked site is opened. HTTPS sites cannot
/// display a block page (the browser shows a connection error), so this notice
/// is the block message for them.
@MainActor
final class BlockAlertController {
    private var panel: NSPanel?
    private var generation = 0
    private var lastShown: [String: Date] = [:]

    /// Do not repeat the notice for the same site more often than this.
    private static let repeatInterval: TimeInterval = 15
    private static let visibleDuration: UInt64 = 4_500_000_000

    func show(_ events: [BlockEvent]) {
        guard let event = events.last else { return }
        let key = event.matchedDomain ?? event.host
        let now = Date()
        if let last = lastShown[key], now.timeIntervalSince(last) < Self.repeatInterval { return }
        lastShown[key] = now
        present(BlockAlertView(site: event.matchedDomain) { [weak self] in self?.hide() })
    }

    func present(_ view: BlockAlertView) {
        let panel = self.panel ?? makePanel()
        self.panel = panel

        let hostingView = NSHostingView(rootView: view)
        hostingView.frame.size = hostingView.fittingSize
        panel.contentView = hostingView
        panel.setContentSize(hostingView.fittingSize)

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let size = panel.frame.size
            panel.setFrameOrigin(NSPoint(x: visible.midX - size.width / 2, y: visible.maxY - size.height - 16))
        }

        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            panel.animator().alphaValue = 1
        }

        generation += 1
        let current = generation
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.visibleDuration)
            guard let self, self.generation == current else { return }
            self.hide()
        }
    }

    func hide() {
        guard let panel else { return }
        generation += 1
        let current = generation
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.3
            panel.animator().alphaValue = 0
        }, completionHandler: {
            Task { @MainActor [weak self] in
                guard let self, self.generation == current else { return }
                panel.orderOut(nil)
            }
        })
    }

    private func makePanel() -> NSPanel {
        let panel = BlockAlertPanel(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 90),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        return panel
    }
}

/// A panel that never takes focus away from the browser.
final class BlockAlertPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

struct BlockAlertView: View {
    let site: String?
    var onDismiss: () -> Void = {}

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(LinearGradient(
                        colors: [Color(red: 0.36, green: 0.36, blue: 0.86), Color(red: 0.55, green: 0.31, blue: 0.85)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ))
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 2) {
                Text(site.map { "\($0) is blocked" } ?? "This site is blocked")
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("Stay focused — it is on your WebBlocker list.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(width: 380)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08))
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onDismiss)
        .accessibilityElement(children: .combine)
    }
}
