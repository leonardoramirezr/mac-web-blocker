import Foundation
import Testing
@testable import WebBlockerCore

@Suite("Blocking rules")
struct BlockerPolicyTests {
    let policy = BlockerPolicy(calendar: TestCalendar.calendar)
    /// Monday 2026-11-30 at noon.
    let monday = TestCalendar.date(2026, 11, 30, 12)
    /// Window on Saturdays 10:00-11:00, so `monday` is outside of it.
    let saturdayWindow = EditWindow(weekdays: [Weekday.saturday], startMinute: minutes(10), endMinute: minutes(11))

    func lockedState(sites: [String] = ["youtube.com"], active: Bool = true) -> BlockerState {
        BlockerState(
            isActive: active,
            activatedAt: active ? monday : nil,
            sites: sites.map { BlockedSite(domain: $0, addedAt: monday) },
            editWindows: [saturdayWindow]
        )
    }

    private func failureCode(_ body: () throws -> Void) -> DaemonFailure.Code? {
        do {
            try body()
            return nil
        } catch let failure as DaemonFailure {
            return failure.code
        } catch {
            return .internalError
        }
    }

    @Test func addingIsAlwaysAllowed() throws {
        var state = lockedState()
        try policy.apply(.addSite(input: "https://www.reddit.com/r/all"), to: &state, at: monday) { .missing }
        #expect(state.sites.map(\.domain) == ["youtube.com", "reddit.com"])
    }

    @Test func addingRejectsDuplicatesAndInvalidInput() {
        var state = lockedState()
        #expect(failureCode { try policy.apply(.addSite(input: "www.youtube.com"), to: &state, at: monday) { .missing } } == .duplicate)
        #expect(failureCode { try policy.apply(.addSite(input: "not a domain"), to: &state, at: monday) { .missing } } == .invalidInput)
        #expect(state.sites.count == 1)
    }

    @Test func editingAndRemovingAreLockedOutsideEditWindows() {
        var state = lockedState()
        let id = state.sites[0].id
        #expect(failureCode { try policy.apply(.removeSite(id: id), to: &state, at: monday) { .granted } } == .editingLocked)
        #expect(failureCode { try policy.apply(.updateSite(id: id, input: "x.com"), to: &state, at: monday) { .granted } } == .editingLocked)
        #expect(state.sites.map(\.domain) == ["youtube.com"])
    }

    @Test func editingAndRemovingWorkInsideEditWindows() throws {
        var state = lockedState(sites: ["youtube.com", "reddit.com"])
        let saturday = TestCalendar.date(2026, 12, 5, 10, 30)
        try policy.apply(.updateSite(id: state.sites[0].id, input: "m.youtube.com"), to: &state, at: saturday) { .missing }
        try policy.apply(.removeSite(id: state.sites[1].id), to: &state, at: saturday) { .missing }
        #expect(state.sites.map(\.domain) == ["m.youtube.com"])
    }

    @Test func editingIsAllowedWhenNoWindowsAreConfigured() throws {
        var state = BlockerState(isActive: true, sites: [BlockedSite(domain: "youtube.com", addedAt: monday)])
        try policy.apply(.removeSite(id: state.sites[0].id), to: &state, at: monday) { .missing }
        #expect(state.sites.isEmpty)
    }

    @Test func updatingToAnExistingDomainFails() {
        var state = BlockerState(sites: [
            BlockedSite(domain: "youtube.com", addedAt: monday),
            BlockedSite(domain: "reddit.com", addedAt: monday),
        ])
        let id = state.sites[1].id
        #expect(failureCode { try policy.apply(.updateSite(id: id, input: "youtube.com"), to: &state, at: monday) { .missing } } == .duplicate)
    }

    @Test func activationIsAlwaysAllowed() throws {
        var state = lockedState(active: false)
        try policy.apply(.activate, to: &state, at: monday) { .missing }
        #expect(state.isActive)
        #expect(state.activatedAt == monday)
    }

    @Test func deactivationRequiresAnAdministrator() throws {
        var state = lockedState()
        #expect(failureCode { try policy.apply(.deactivate, to: &state, at: monday) { .missing } } == .authorizationRequired)
        #expect(failureCode { try policy.apply(.deactivate, to: &state, at: monday) { .denied } } == .authorizationDenied)
        #expect(state.isActive)
        try policy.apply(.deactivate, to: &state, at: monday) { .granted }
        #expect(!state.isActive)
        #expect(state.activatedAt == nil)
    }

    @Test func deactivationRequiresAdministratorEvenInsideEditWindows() {
        var state = lockedState()
        let saturday = TestCalendar.date(2026, 12, 5, 10, 30)
        #expect(failureCode { try policy.apply(.deactivate, to: &state, at: saturday) { .missing } } == .authorizationRequired)
    }

    @Test func deactivatingAnInactiveBlockerDoesNotAskForAuthorization() throws {
        var state = lockedState(active: false)
        var asked = false
        try policy.apply(.deactivate, to: &state, at: monday) {
            asked = true
            return .missing
        }
        #expect(!asked)
    }

    @Test func changingWindowsOutsideAWindowRequiresAnAdministrator() throws {
        var state = lockedState()
        let everyDay = EditWindow(weekdays: Array(1...7), startMinute: 0, endMinute: 0)
        #expect(failureCode { try policy.apply(.setEditWindows([everyDay]), to: &state, at: monday) { .missing } } == .authorizationRequired)
        #expect(state.editWindows == [saturdayWindow])
        try policy.apply(.setEditWindows([everyDay]), to: &state, at: monday) { .granted }
        #expect(state.editWindows == [everyDay])
    }

    @Test func changingWindowsInsideAWindowNeedsNoAdministrator() throws {
        var state = lockedState()
        let saturday = TestCalendar.date(2026, 12, 5, 10, 30)
        try policy.apply(.setEditWindows([]), to: &state, at: saturday) { .missing }
        #expect(state.editWindows.isEmpty)
    }

    @Test func windowsAreValidatedAndNormalized() throws {
        let window = EditWindow(weekdays: [7, 1, 7], startMinute: 60, endMinute: 120)
        let validated = try BlockerPolicy.validated([window])
        #expect(validated[0].weekdays == [1, 7])

        #expect(throws: DaemonFailure.self) {
            try BlockerPolicy.validated([EditWindow(weekdays: [], startMinute: 0, endMinute: 60)])
        }
        #expect(throws: DaemonFailure.self) {
            try BlockerPolicy.validated([EditWindow(weekdays: [8], startMinute: 0, endMinute: 60)])
        }
        #expect(throws: DaemonFailure.self) {
            try BlockerPolicy.validated([EditWindow(weekdays: [1], startMinute: 0, endMinute: 1440)])
        }
    }
}
