import WebBlockerCore
import SwiftUI

/// Sheet that edits the weekly edit windows.
struct ScheduleEditorView: View {
    let requiresAdministrator: Bool
    let onSave: ([EditWindow]) async -> Bool

    @State private var windows: [EditWindow]
    @State private var isSaving = false
    @Environment(\.dismiss) private var dismiss

    init(windows: [EditWindow], requiresAdministrator: Bool, onSave: @escaping ([EditWindow]) async -> Bool) {
        _windows = State(initialValue: windows)
        self.requiresAdministrator = requiresAdministrator
        self.onSave = onSave
    }

    private var isValid: Bool {
        windows.allSatisfy { !$0.weekdays.isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Edit windows")
                    .font(.title2.bold())
                Text("Sites can only be edited or removed during these weekly windows. Adding sites is always allowed.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if requiresAdministrator {
                    Label("You are outside an edit window, so saving requires an administrator password.", systemImage: "lock.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)
                        .padding(.top, 4)
                }
            }
            .padding(20)

            Divider()

            ScrollView {
                VStack(spacing: 12) {
                    if windows.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "calendar.badge.plus")
                                .font(.largeTitle)
                                .foregroundStyle(.secondary)
                            Text("No edit windows. Without them, sites can be edited at any time.")
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                    }
                    ForEach($windows) { $window in
                        EditWindowEditor(window: $window) {
                            let id = window.id
                            windows.removeAll { $0.id == id }
                        }
                    }
                }
                .padding(20)
            }

            Divider()

            HStack {
                Menu {
                    ForEach(Preset.all) { preset in
                        Button(preset.title) {
                            windows.append(preset.makeWindow())
                        }
                    }
                } label: {
                    Label("Add Window", systemImage: "plus")
                }
                .fixedSize()

                Spacer()

                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(requiresAdministrator ? "Save…" : "Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!isValid || isSaving)
            }
            .padding(16)
        }
        .frame(width: 580, height: 540)
    }

    private func save() {
        isSaving = true
        Task {
            let saved = await onSave(windows)
            isSaving = false
            if saved {
                dismiss()
            }
        }
    }

    struct Preset: Identifiable {
        let id: String
        let weekdays: [Int]
        let start: Int
        let end: Int

        var title: String {
            "\(Formatting.weekdays(weekdays)), \(Formatting.timeOfDay(start)) – \(Formatting.timeOfDay(end))"
        }

        func makeWindow() -> EditWindow {
            EditWindow(weekdays: weekdays, startMinute: start, endMinute: end)
        }

        static let all = [
            Preset(id: "weekends", weekdays: [1, 7], start: 10 * 60, end: 11 * 60),
            Preset(id: "evenings", weekdays: Array(1...7), start: 20 * 60, end: 20 * 60 + 30),
            Preset(id: "lunch", weekdays: [2, 3, 4, 5, 6], start: 13 * 60, end: 13 * 60 + 30),
            Preset(id: "sunday", weekdays: [1], start: 18 * 60, end: 19 * 60),
        ]
    }
}

struct EditWindowEditor: View {
    @Binding var window: EditWindow
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                ForEach(Formatting.orderedWeekdays(), id: \.self) { weekday in
                    Toggle(Formatting.shortWeekday(weekday), isOn: binding(for: weekday))
                        .toggleStyle(.button)
                }
                Spacer()
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("Delete this window")
            }
            HStack(spacing: 14) {
                DatePicker("From", selection: time(\.startMinute), displayedComponents: .hourAndMinute)
                    .fixedSize()
                DatePicker("to", selection: time(\.endMinute), displayedComponents: .hourAndMinute)
                    .fixedSize()
                Spacer()
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if window.weekdays.isEmpty {
                Text("Choose at least one day.")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.secondary.opacity(0.25))
        )
    }

    private var summary: String {
        let length = Formatting.duration(minutes: window.durationMinutes)
        return window.endsNextDay && window.durationMinutes < EditWindow.minutesPerDay ? "\(length), ends the next day" : length
    }

    private func binding(for weekday: Int) -> Binding<Bool> {
        Binding(
            get: { window.weekdays.contains(weekday) },
            set: { isOn in
                var days = Set(window.weekdays)
                if isOn { days.insert(weekday) } else { days.remove(weekday) }
                window.weekdays = days.sorted()
            }
        )
    }

    private func time(_ keyPath: WritableKeyPath<EditWindow, Int>) -> Binding<Date> {
        Binding(
            get: { Formatting.referenceDate(forMinute: window[keyPath: keyPath]) },
            set: { window[keyPath: keyPath] = Formatting.minuteOfDay($0) }
        )
    }
}
