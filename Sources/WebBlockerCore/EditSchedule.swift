import Foundation

/// Evaluates weekly edit windows against wall-clock time.
public struct EditSchedule: Sendable {
    public var windows: [EditWindow]
    public var calendar: Calendar

    public init(windows: [EditWindow], calendar: Calendar = EditSchedule.makeCalendar()) {
        self.windows = windows
        self.calendar = calendar
    }

    /// Gregorian calendar in the current system time zone. Weekday numbers in
    /// `EditWindow` always follow the Gregorian convention (1 = Sunday).
    public static func makeCalendar(timeZone: TimeZone = .current) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    /// Edit access at `date`.
    public func access(at date: Date) -> EditAccess {
        guard !windows.isEmpty else { return .unrestricted }
        let intervals = mergedOccurrences(around: date)
        if let current = intervals.first(where: { $0.start <= date && date < $0.end }) {
            return .open(until: current.end)
        }
        let next = intervals.first(where: { $0.start > date })?.start
        return .locked(nextOpening: next)
    }

    /// Concrete occurrences of every window from two days before to eight days
    /// after `date`, merged where they overlap or touch.
    public func mergedOccurrences(around date: Date) -> [DateInterval] {
        let startOfToday = calendar.startOfDay(for: date)
        var occurrences: [DateInterval] = []
        for dayOffset in -2...8 {
            guard let day = calendar.date(byAdding: .day, value: dayOffset, to: startOfToday) else { continue }
            let weekday = calendar.component(.weekday, from: day)
            for window in windows where window.weekdays.contains(weekday) {
                if let interval = occurrence(of: window, startingOn: day) {
                    occurrences.append(interval)
                }
            }
        }
        return Self.merge(occurrences)
    }

    /// The occurrence of `window` that starts on the given day (any time of that day).
    public func occurrence(of window: EditWindow, startingOn day: Date) -> DateInterval? {
        let startOfDay = calendar.startOfDay(for: day)
        guard let start = wallClock(window.startMinute, on: startOfDay) else { return nil }
        let endDay = window.endsNextDay ? calendar.date(byAdding: .day, value: 1, to: startOfDay) : startOfDay
        guard let endDay, let end = wallClock(window.endMinute, on: endDay), end > start else { return nil }
        return DateInterval(start: start, end: end)
    }

    private func wallClock(_ minute: Int, on day: Date) -> Date? {
        calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day)
    }

    static func merge(_ intervals: [DateInterval]) -> [DateInterval] {
        let sorted = intervals.sorted { $0.start < $1.start }
        var merged: [DateInterval] = []
        for interval in sorted {
            if let last = merged.last, interval.start <= last.end {
                merged[merged.count - 1] = DateInterval(start: last.start, end: max(last.end, interval.end))
            } else {
                merged.append(interval)
            }
        }
        return merged
    }
}
