import WebBlockerCore
import SwiftUI

struct EditWindowsSection: View {
    let status: DaemonStatus
    let now: Date
    let onEdit: () -> Void

    var body: some View {
        Section {
            AccessBanner(access: status.editAccess, now: now)

            if !status.editWindows.isEmpty {
                ForEach(status.editWindows) { window in
                    HStack {
                        Image(systemName: "calendar")
                            .foregroundStyle(.secondary)
                        Text(Formatting.weekdays(window.weekdays))
                        Spacer()
                        Text(Formatting.timeRange(window))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }

            HStack {
                Spacer()
                Button(status.editAccess.allowsEditing ? "Change Edit Windows…" : "Change Edit Windows (Admin)…", action: onEdit)
                    .help(status.editAccess.allowsEditing
                        ? "Edit windows can be changed now."
                        : "Outside an edit window, changing them requires an administrator password.")
            }
        } header: {
            Text("Edit windows")
        }
    }
}

struct AccessBanner: View {
    let access: EditAccess
    let now: Date

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(color)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .fontWeight(.medium)
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
    }

    private var icon: String {
        switch access {
        case .unrestricted: return "exclamationmark.triangle.fill"
        case .open: return "lock.open.fill"
        case .locked: return "lock.fill"
        }
    }

    private var color: Color {
        switch access {
        case .unrestricted: return .orange
        case .open: return .green
        case .locked: return .indigo
        }
    }

    private var title: String {
        switch access {
        case .unrestricted: return "No edit windows set"
        case .open: return "An edit window is open"
        case .locked: return "Editing is locked"
        }
    }

    private var detail: String {
        switch access {
        case .unrestricted:
            return "Sites can be edited or removed at any time. Add edit windows so the list can only be changed at times you plan ahead, not on impulse."
        case .open(let until):
            return Formatting.sentence("You can edit and remove sites until \(Formatting.moment(until, relativeTo: now))")
        case .locked(let next):
            guard let next else { return "There is no upcoming edit window." }
            return Formatting.sentence("Sites can be edited or removed again \(Formatting.moment(next, relativeTo: now))")
        }
    }
}
