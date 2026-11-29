import WebBlockerCore
import SwiftUI

struct SitesSection: View {
    @ObservedObject var model: AppModel
    let status: DaemonStatus
    @State private var newSite = ""
    @State private var addError: String?
    @State private var isAdding = false

    private var canEdit: Bool { status.editAccess.allowsEditing }

    var body: some View {
        Section {
            HStack(spacing: 8) {
                TextField("Site", text: $newSite, prompt: Text("Domain or URL, e.g. youtube.com"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(add)
                Button(action: add) {
                    Label("Add", systemImage: "plus")
                }
                .disabled(newSite.trimmed.isEmpty || isAdding)
            }
            if let addError {
                Text(addError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            if status.sites.isEmpty {
                Text("No sites yet. Everything you add is blocked in every browser while blocking is on.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(status.sites.reversed()) { site in
                    SiteRow(
                        site: site,
                        canEdit: canEdit,
                        lockMessage: lockMessage,
                        onSave: { input in await model.updateSite(id: site.id, input: input) },
                        onRemove: { await model.removeSite(id: site.id) }
                    )
                }
            }
        } header: {
            Text("Blocked sites")
        } footer: {
            Text(footer)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var lockMessage: String {
        if case .locked(let next) = status.editAccess, let next {
            return "Locked until the next edit window (\(Formatting.moment(next, relativeTo: model.now)))."
        }
        return "Sites can only be edited or removed during an edit window."
    }

    private var footer: String {
        var text = "Adding is always allowed. Each entry blocks the whole domain, including its www., m. and mobile. versions; paths are ignored."
        if !canEdit {
            text += " Editing and removing are locked until the next edit window."
        }
        return text
    }

    private func add() {
        let input = newSite.trimmed
        guard !input.isEmpty, !isAdding else { return }
        isAdding = true
        Task {
            if let error = await model.addSite(input) {
                addError = error
            } else {
                addError = nil
                newSite = ""
            }
            isAdding = false
        }
    }
}

struct SiteRow: View {
    let site: BlockedSite
    let canEdit: Bool
    let lockMessage: String
    let onSave: (String) async -> String?
    let onRemove: () async -> Void

    @State private var isEditing = false
    @State private var draft = ""
    @State private var error: String?
    @State private var isWorking = false

    var body: some View {
        if isEditing && canEdit {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    TextField("Domain", text: $draft)
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(save)
                    Button("Save", action: save)
                        .disabled(draft.trimmed.isEmpty || isWorking)
                    Button("Cancel") {
                        isEditing = false
                        error = nil
                    }
                }
                if let error {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        } else {
            HStack(spacing: 10) {
                Image(systemName: "globe")
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(site.domain)
                        .font(.body.weight(.medium))
                    Text("Added \(site.addedAt.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if canEdit {
                    Button {
                        draft = site.domain
                        error = nil
                        isEditing = true
                    } label: {
                        Image(systemName: "pencil")
                    }
                    .buttonStyle(.borderless)
                    .help("Edit")
                    Button(role: .destructive) {
                        isWorking = true
                        Task {
                            await onRemove()
                            isWorking = false
                        }
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .disabled(isWorking)
                    .help("Remove")
                } else {
                    Image(systemName: "lock.fill")
                        .foregroundStyle(.tertiary)
                        .help(lockMessage)
                        .accessibilityLabel(lockMessage)
                }
            }
        }
    }

    private func save() {
        let input = draft.trimmed
        guard !input.isEmpty, !isWorking else { return }
        isWorking = true
        Task {
            if let message = await onSave(input) {
                error = message
            } else {
                error = nil
                isEditing = false
            }
            isWorking = false
        }
    }
}
