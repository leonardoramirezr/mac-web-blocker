import Foundation
import Testing
@testable import WebBlockerCore

@Suite("Edit windows")
struct EditScheduleTests {
    let calendar = TestCalendar.calendar

    // 2026-11-30 is a Monday.
    @Test func referenceDatesHaveExpectedWeekdays() {
        #expect(calendar.component(.weekday, from: TestCalendar.date(2026, 11, 30)) == Weekday.monday)
        #expect(calendar.component(.weekday, from: TestCalendar.date(2026, 12, 5)) == Weekday.saturday)
    }

    @Test func noWindowsMeansUnrestricted() {
        let schedule = EditSchedule(windows: [], calendar: calendar)
        #expect(schedule.access(at: TestCalendar.date(2026, 11, 30, 12)) == .unrestricted)
    }

    @Test func insideWindowIsOpenUntilItsEnd() {
        let window = EditWindow(weekdays: [Weekday.monday], startMinute: minutes(9), endMinute: minutes(10))
        let schedule = EditSchedule(windows: [window], calendar: calendar)
        #expect(schedule.access(at: TestCalendar.date(2026, 11, 30, 9, 30)) == .open(until: TestCalendar.date(2026, 11, 30, 10)))
        #expect(schedule.access(at: TestCalendar.date(2026, 11, 30, 9, 0)) == .open(until: TestCalendar.date(2026, 11, 30, 10)))
    }

    @Test func endIsExclusiveAndNextOpeningIsReported() {
        let window = EditWindow(weekdays: [Weekday.monday], startMinute: minutes(9), endMinute: minutes(10))
        let schedule = EditSchedule(windows: [window], calendar: calendar)
        #expect(schedule.access(at: TestCalendar.date(2026, 11, 30, 10)) == .locked(nextOpening: TestCalendar.date(2026, 12, 7, 9)))
        #expect(schedule.access(at: TestCalendar.date(2026, 11, 30, 8, 59)) == .locked(nextOpening: TestCalendar.date(2026, 11, 30, 9)))
    }

    @Test func overnightWindowCoversBothDays() {
        // Saturday 23:00 -> Sunday 01:00
        let window = EditWindow(weekdays: [Weekday.saturday], startMinute: minutes(23), endMinute: minutes(1))
        let schedule = EditSchedule(windows: [window], calendar: calendar)
        let end = TestCalendar.date(2026, 12, 6, 1)
        #expect(schedule.access(at: TestCalendar.date(2026, 12, 5, 23, 30)) == .open(until: end))
        #expect(schedule.access(at: TestCalendar.date(2026, 12, 6, 0, 30)) == .open(until: end))
        #expect(schedule.access(at: TestCalendar.date(2026, 12, 6, 1)).allowsEditing == false)
        // Sunday 23:30 is not part of the window (it only starts on Saturdays).
        #expect(schedule.access(at: TestCalendar.date(2026, 12, 6, 23, 30)).allowsEditing == false)
    }

    @Test func adjacentWindowsAreMerged() {
        let first = EditWindow(weekdays: [Weekday.monday], startMinute: minutes(9), endMinute: minutes(10))
        let second = EditWindow(weekdays: [Weekday.monday], startMinute: minutes(10), endMinute: minutes(11))
        let schedule = EditSchedule(windows: [first, second], calendar: calendar)
        #expect(schedule.access(at: TestCalendar.date(2026, 11, 30, 9, 15)) == .open(until: TestCalendar.date(2026, 11, 30, 11)))
    }

    @Test func equalStartAndEndMeansWholeDay() {
        let window = EditWindow(weekdays: [Weekday.wednesday], startMinute: 0, endMinute: 0)
        #expect(window.durationMinutes == 24 * 60)
        let schedule = EditSchedule(windows: [window], calendar: calendar)
        #expect(schedule.access(at: TestCalendar.date(2026, 12, 2, 12)) == .open(until: TestCalendar.date(2026, 12, 3, 0)))
        #expect(schedule.access(at: TestCalendar.date(2026, 12, 3, 0, 1)).allowsEditing == false)
    }

    @Test func multipleDaysPickTheClosestOpening() {
        let window = EditWindow(weekdays: [Weekday.saturday, Weekday.sunday], startMinute: minutes(10), endMinute: minutes(11))
        let schedule = EditSchedule(windows: [window], calendar: calendar)
        // Monday -> next Saturday at 10:00.
        #expect(schedule.access(at: TestCalendar.date(2026, 11, 30, 12)) == .locked(nextOpening: TestCalendar.date(2026, 12, 5, 10)))
        // Saturday after the window -> Sunday at 10:00.
        #expect(schedule.access(at: TestCalendar.date(2026, 12, 5, 12)) == .locked(nextOpening: TestCalendar.date(2026, 12, 6, 10)))
    }

    @Test func handlesDaylightSavingTransitions() {
        let newYork = EditSchedule.makeCalendar(timeZone: TimeZone(identifier: "America/New_York")!)
        // 2026-03-08 is the Sunday DST starts in the US (02:00 -> 03:00).
        let window = EditWindow(weekdays: [Weekday.sunday], startMinute: minutes(1, 30), endMinute: minutes(4))
        let schedule = EditSchedule(windows: [window], calendar: newYork)
        let inside = TestCalendar.date(2026, 3, 8, 3, 15, calendar: newYork)
        #expect(schedule.access(at: inside) == .open(until: TestCalendar.date(2026, 3, 8, 4, calendar: newYork)))
    }
}
