import WebBlockerCore
import SwiftUI

/// Root view of the main window.
struct MainView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Group {
            switch model.helperState {
            case .checking:
                ProgressView("Connecting to the WebBlocker helper…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .notInstalled:
                SetupView(model: model)
            case .unreachable(let message):
                UnreachableView(model: model, message: message)
            case .running:
                if let status = model.status {
                    DashboardView(model: model, status: status)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .frame(minWidth: 500, minHeight: 480)
    }
}

struct DashboardView: View {
    @ObservedObject var model: AppModel
    let status: DaemonStatus
    @State private var isEditingSchedule = false

    var body: some View {
        Form {
            StatusSection(model: model, status: status)
            SitesSection(model: model, status: status)
            EditWindowsSection(status: status, now: model.now) {
                isEditingSchedule = true
            }
            HelperSection(model: model, status: status)
        }
        .formStyle(.grouped)
        .sheet(isPresented: $isEditingSchedule) {
            ScheduleEditorView(
                windows: status.editWindows,
                requiresAdministrator: !status.editAccess.allowsEditing
            ) { windows in
                await model.saveEditWindows(windows)
            }
        }
    }
}

// MARK: - Status

struct StatusSection: View {
    @ObservedObject var model: AppModel
    let status: DaemonStatus

    var body: some View {
        Section {
            HStack(alignment: .center, spacing: 14) {
                ShieldBadge(isActive: status.isActive)
                VStack(alignment: .leading, spacing: 3) {
                    Text(status.isActive ? "Blocking is on" : "Blocking is off")
                        .font(.title3.weight(.semibold))
                    Text(subtitle)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                if status.isActive {
                    Button {
                        Task { await model.deactivate() }
                    } label: {
                        Label("Turn Off…", systemImage: "lock.fill")
                    }
                    .help("Turning blocking off requires an administrator password.")
                } else {
                    Button("Turn On") {
                        Task { await model.activate() }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
            }
            .padding(.vertical, 4)

            if let error = status.enforcement.lastError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }
            if status.isActive, status.enforcement.quicBlocked == false {
                Label(
                    "QUIC could not be blocked, so some browsers may still reach blocked sites. \(status.enforcement.quicError ?? "")",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.callout)
                .foregroundStyle(.orange)
            }
        }
    }

    private var subtitle: String {
        let sites = Formatting.sitesCount(status.sites.count)
        if status.isActive {
            let since = status.activatedAt.map { " since \(Formatting.moment($0, relativeTo: status.serverTime))" } ?? ""
            return Formatting.sentence("\(sites) blocked in every browser\(since)")
        }
        if status.sites.isEmpty {
            return "Add the sites that distract you, then turn blocking on."
        }
        return "\(sites) ready to be blocked."
    }
}

struct ShieldBadge: View {
    let isActive: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(isActive ? Color.green.opacity(0.18) : Color.secondary.opacity(0.14))
            Image(systemName: isActive ? "shield.lefthalf.filled" : "shield.slash")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(isActive ? Color.green : Color.secondary)
        }
        .frame(width: 46, height: 46)
        .accessibilityHidden(true)
    }
}

// MARK: - Helper

struct HelperSection: View {
    @ObservedObject var model: AppModel
    let status: DaemonStatus
    @State private var isConfirmingUninstall = false

    var body: some View {
        Section("Helper") {
            Toggle("Show a notice when a blocked site is opened", isOn: $model.showsBlockAlerts)

            LabeledContent("Background helper") {
                Text(helperDescription)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }

            if model.isHelperOutdated {
                HStack {
                    Label("The helper does not match this copy of the app.", systemImage: "arrow.triangle.2.circlepath")
                        .foregroundStyle(.orange)
                    Spacer()
                    Button("Update…") {
                        Task { await model.installHelper() }
                    }
                    .disabled(model.activity != .idle)
                }
            }

            if !model.usesCustomSocket {
                HStack {
                    Spacer()
                    Button("Reinstall Helper…") {
                        Task { await model.installHelper() }
                    }
                    Button("Uninstall…", role: .destructive) {
                        isConfirmingUninstall = true
                    }
                }
                .disabled(model.activity != .idle)
            }
        }
        .confirmationDialog("Uninstall the WebBlocker helper?", isPresented: $isConfirmingUninstall) {
            Button("Uninstall Helper", role: .destructive) {
                Task { await model.uninstallHelper() }
            }
        } message: {
            Text("All WebBlocker entries are removed from /etc/hosts, so every site becomes reachable again. Your block list is kept. An administrator password is required.")
        }
    }

    private var helperDescription: String {
        var parts = ["Running", "v\(status.daemonVersion)"]
        if status.isActive {
            if let address = status.enforcement.blockAddress {
                parts.append("sites resolve to \(address)")
            }
            if !status.enforcement.httpsListenerRunning {
                parts.append("notices unavailable")
            }
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Unreachable

struct UnreachableView: View {
    @ObservedObject var model: AppModel
    let message: String

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.shield")
                .font(.system(size: 46, weight: .semibold))
                .foregroundStyle(.orange)
            Text("The helper is not responding")
                .font(.title2.bold())
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Text("If you just installed or updated it, wait a few seconds. Sites that were blocked stay blocked in the meantime.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 400)
            HStack {
                Button("Try Again") {
                    Task { await model.refresh() }
                }
                if !model.usesCustomSocket {
                    Button("Reinstall Helper…") {
                        Task { await model.installHelper() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.activity != .idle)
                }
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
