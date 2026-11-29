import AppKit
import Combine
import WebBlockerCore

/// Actions of the menu bar menu that need the app delegate.
@MainActor
protocol StatusMenuActions: AnyObject {
    func showMainWindow()
}

/// Menu bar icon and menu.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let model: AppModel
    private weak var actions: StatusMenuActions?
    private var cancellable: AnyCancellable?

    init(model: AppModel, actions: StatusMenuActions) {
        self.model = model
        self.actions = actions
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu

        cancellable = model.objectWillChange.sink { [weak self] _ in
            // objectWillChange fires before the new values are stored.
            Task { @MainActor in self?.updateButton() }
        }
        updateButton()
    }

    private func updateButton() {
        let symbol: String
        let description: String
        switch model.helperState {
        case .running where model.status?.isActive == true:
            symbol = "shield.lefthalf.filled"
            description = "WebBlocker: blocking is on"
        case .running:
            symbol = "shield"
            description = "WebBlocker: blocking is off"
        case .checking:
            symbol = "shield"
            description = "WebBlocker"
        case .notInstalled, .unreachable:
            symbol = "exclamationmark.shield"
            description = "WebBlocker: the helper needs attention"
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: description)
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.toolTip = description
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        switch model.helperState {
        case .running:
            if let status = model.status {
                addInfo(to: menu, status.isActive ? "Blocking is on" : "Blocking is off", bold: true)
                addInfo(to: menu, "\(Formatting.sitesCount(status.sites.count)) on the block list")
                addInfo(to: menu, Formatting.accessSummary(status.editAccess))
                menu.addItem(.separator())
                if status.isActive {
                    addAction(to: menu, "Turn Off Blocking…", symbol: "lock.fill", action: #selector(deactivate))
                } else {
                    addAction(to: menu, "Turn On Blocking", symbol: "shield.lefthalf.filled", action: #selector(activate))
                }
            }
        case .checking:
            addInfo(to: menu, "Connecting to the helper…", bold: true)
        case .notInstalled:
            addInfo(to: menu, "The helper is not installed", bold: true)
        case .unreachable:
            addInfo(to: menu, "The helper is not responding", bold: true)
        }

        addAction(to: menu, "Open WebBlocker…", symbol: "macwindow", action: #selector(openWindow))
        menu.addItem(.separator())
        let quitTitle = model.requiresAdministratorToQuit ? "Quit WebBlocker…" : "Quit WebBlocker"
        addAction(to: menu, quitTitle, symbol: nil, action: #selector(quit), keyEquivalent: "q")
    }

    private func addInfo(to menu: NSMenu, _ title: String, bold: Bool = false) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        if bold {
            item.attributedTitle = NSAttributedString(string: title, attributes: [
                .font: NSFont.menuFont(ofSize: 0).withTraits(.bold),
            ])
        }
        menu.addItem(item)
    }

    private func addAction(to menu: NSMenu, _ title: String, symbol: String?, action: Selector, keyEquivalent: String = "") {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = self
        if let symbol {
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
        menu.addItem(item)
    }

    // MARK: - Actions

    @objc private func activate() {
        Task { await model.activate() }
    }

    @objc private func deactivate() {
        Task { await model.deactivate() }
    }

    @objc private func openWindow() {
        actions?.showMainWindow()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

private extension NSFont {
    func withTraits(_ traits: NSFontDescriptor.SymbolicTraits) -> NSFont {
        let descriptor = fontDescriptor.withSymbolicTraits(traits)
        return NSFont(descriptor: descriptor, size: pointSize) ?? self
    }
}
