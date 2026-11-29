import AppKit
import CoreServices
import WebBlockerCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, StatusMenuActions {
    private let model = AppModel.live()
    private lazy var mainWindowController = MainWindowController(model: model)
    private let blockAlertController = BlockAlertController()
    private var statusItemController: StatusItemController?
    private var isTerminationApproved = false
    private var isConfirmingQuit = false
    private var isPoweringOff = false

    // MARK: - Launch

    func applicationWillFinishLaunching(_ notification: Notification) {
        // launchd may start a second copy (login agent) while one is already running.
        if let identifier = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
               .contains(where: { $0.processIdentifier != getpid() }) {
            DistributedNotificationCenter.default().postNotificationName(
                Notification.Name(WebBlockerIdentifiers.showWindowNotification),
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
            exit(0)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenuBuilder.make()
        ProcessInfo.processInfo.disableAutomaticTermination("WebBlocker shows the blocking state in the menu bar.")

        statusItemController = StatusItemController(model: model, actions: self)
        model.onBlockEvents = { [weak self] events in
            self?.blockAlertController.show(events)
        }
        model.errorPresenter = { [weak self] title, message in
            self?.presentAlert(title: title, message: message)
        }

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(willPowerOff(_:)),
            name: NSWorkspace.willPowerOffNotification,
            object: nil
        )
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(showWindowRequested(_:)),
            name: Notification.Name(WebBlockerIdentifiers.showWindowNotification),
            object: nil
        )

        model.start()
        #if DEBUG
        DebugCapture.installIfRequested()
        #endif

        // Stay in the menu bar when started at login, unless setup is still needed.
        let launchedAtLogin = ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] == WebBlockerIdentifiers.agentLabel
        if !launchedAtLogin || (!model.usesCustomSocket && !HelperInstaller.isInstalled) {
            showMainWindow()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // MARK: - Quitting requires an administrator

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if isTerminationApproved || isSessionEnding() {
            return .terminateNow
        }
        guard model.requiresAdministratorToQuit else {
            return .terminateNow
        }
        // Cancel this attempt and ask asynchronously. (`.terminateLater` would spin
        // the run loop in a modal mode in which main actor tasks never run.)
        if !isConfirmingQuit {
            isConfirmingQuit = true
            Task { @MainActor in
                let approved = await confirmQuit()
                isConfirmingQuit = false
                if approved {
                    isTerminationApproved = true
                    NSApp.terminate(nil)
                }
            }
        }
        return .terminateCancel
    }

    private func confirmQuit() async -> Bool {
        AppActivation.activate()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Quit WebBlocker and turn off blocking?"
        alert.informativeText = model.status == nil
            ? "WebBlocker cannot reach its helper right now. Quitting requires an administrator password."
            : "Blocking is on. Quitting WebBlocker turns blocking off, which requires an administrator password."
        alert.addButton(withTitle: "Keep Focusing")
        alert.addButton(withTitle: "Turn Off & Quit…")
        guard alert.runModal() == .alertSecondButtonReturn else { return false }
        return await model.authorizeQuit()
    }

    /// Never block logout, restart or shutdown. Blocking stays on (the helper keeps running).
    private func isSessionEnding() -> Bool {
        if isPoweringOff { return true }
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              let descriptor = event.attributeDescriptor(forKeyword: kAEQuitReason) else {
            return false
        }
        // The reason may be sent as an enumeration or as a type code.
        let reasons: Set<OSType> = [descriptor.enumCodeValue, descriptor.typeCodeValue]
        let endingReasons: Set<OSType> = [kAELogOut, kAEReallyLogOut, kAEShowRestartDialog, kAEShowShutdownDialog, kAERestart, kAEShutDown]
        return !reasons.isDisjoint(with: endingReasons)
    }

    @objc private func willPowerOff(_ notification: Notification) {
        isPoweringOff = true
    }

    // MARK: - Windows and alerts

    @objc private func showWindowRequested(_ notification: Notification) {
        showMainWindow()
    }

    func showMainWindow() {
        mainWindowController.show()
    }

    private func presentAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        if let window = mainWindowController.visibleWindow {
            alert.beginSheetModal(for: window)
        } else {
            AppActivation.activate()
            alert.runModal()
        }
    }
}
