import WebBlockerCore
import Foundation

/// Human readable texts for dates, edit windows and access states.
enum Formatting {
    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    /// "today at 10:00", "tomorrow at 9:30", "Saturday at 10:00" or a full date.
    static func moment(_ date: Date, relativeTo now: Date = Date()) -> String {
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) {
            return "today at \(time(date))"
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return "tomorrow at \(time(date))"
        }
        if date > now, date.timeIntervalSince(now) < 6 * 24 * 3600 {
            return "\(date.formatted(.dateTime.weekday(.wide))) at \(time(date))"
        }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    /// Weekday numbers (1 = Sunday) in the order of the user's calendar.
    static func orderedWeekdays(calendar: Calendar = .current) -> [Int] {
        (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
    }

    static func shortWeekday(_ weekday: Int) -> String {
        Calendar.current.shortWeekdaySymbols[weekday - 1]
    }

    static func weekdays(_ days: [Int]) -> String {
        let set = Set(days)
        switch set {
        case Set(1...7): return "Every day"
        case [2, 3, 4, 5, 6]: return "Weekdays"
        case [1, 7]: return "Weekends"
        default: return orderedWeekdays().filter(set.contains).map(shortWeekday).joined(separator: ", ")
        }
    }

    /// A date on a day without daylight saving changes, used to edit times of day.
    static func referenceDate(forMinute minute: Int) -> Date {
        let calendar = Calendar.current
        let base = calendar.date(from: DateComponents(year: 2001, month: 1, day: 1)) ?? Date(timeIntervalSinceReferenceDate: 0)
        return calendar.date(byAdding: .minute, value: minute, to: base) ?? base
    }

    static func minuteOfDay(_ date: Date) -> Int {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }

    static func timeOfDay(_ minute: Int) -> String {
        time(referenceDate(forMinute: minute))
    }

    static func timeRange(_ window: EditWindow) -> String {
        if window.durationMinutes == EditWindow.minutesPerDay && window.startMinute == 0 {
            return "All day"
        }
        let range = "\(timeOfDay(window.startMinute)) – \(timeOfDay(window.endMinute))"
        return window.endsNextDay ? "\(range) (next day)" : range
    }

    static func duration(minutes: Int) -> String {
        let hours = minutes / 60
        let rest = minutes % 60
        switch (hours, rest) {
        case (0, _): return "\(rest) min"
        case (_, 0): return "\(hours) h"
        default: return "\(hours) h \(rest) min"
        }
    }

    /// Ends `text` with a period unless it already ends with one (localized
    /// times such as "10:00 a.m." already do).
    static func sentence(_ text: String) -> String {
        guard let last = text.last, !".!?".contains(last) else { return text }
        return text + "."
    }

    static func sitesCount(_ count: Int) -> String {
        count == 1 ? "1 site" : "\(count) sites"
    }

    /// One line describing the edit access, e.g. for the menu bar menu.
    static func accessSummary(_ access: EditAccess, now: Date = Date()) -> String {
        switch access {
        case .unrestricted:
            return "No edit windows: the list can be edited at any time"
        case .open(let until):
            return "Edit window open until \(moment(until, relativeTo: now))"
        case .locked(let next):
            guard let next else { return "Editing locked" }
            return "Editing locked · next window \(moment(next, relativeTo: now))"
        }
    }
}

extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
