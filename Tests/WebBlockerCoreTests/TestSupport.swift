import Foundation
@testable import WebBlockerCore

enum TestCalendar {
    /// A fixed time zone without daylight saving time keeps the tests deterministic.
    static let calendar = EditSchedule.makeCalendar(timeZone: TimeZone(identifier: "America/Mexico_City")!)

    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, calendar: Calendar = calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }
}

enum Weekday {
    static let sunday = 1
    static let monday = 2
    static let tuesday = 3
    static let wednesday = 4
    static let thursday = 5
    static let friday = 6
    static let saturday = 7
}

func minutes(_ hour: Int, _ minute: Int = 0) -> Int {
    hour * 60 + minute
}
