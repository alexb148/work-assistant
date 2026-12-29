import Foundation
import Testing

struct BreakCountdownTests {
    private let nine = 9 * 60

    @Test func countsFromTheAnchorDuringTheDay() {
        let anchor = date(2026, 6, 10, 11, 20)
        #expect(BreakReminderManager.countdownStart(anchor: anchor, startMinutesOfDay: nine, at: date(2026, 6, 10, 12)) == anchor)
    }

    @Test func leftRunningOvernightCountsFromTheStartOfTheDay() {
        let start = BreakReminderManager.countdownStart(
            anchor: date(2026, 6, 9, 16, 30), startMinutesOfDay: nine, at: date(2026, 6, 10, 9, 1)
        )
        #expect(start == date(2026, 6, 10, 9))
    }

    @Test func launchedBeforeWorkCountsFromTheStartOfTheDay() {
        let start = BreakReminderManager.countdownStart(
            anchor: date(2026, 6, 10, 7, 15), startMinutesOfDay: nine + 30, at: date(2026, 6, 10, 10)
        )
        #expect(start == date(2026, 6, 10, 9, 30))
    }

    @Test(arguments: [(3, 29), (10, 25)])
    func isRightOnTheDayTheClocksChange(month: Int, day: Int) throws {
        var london = Calendar(identifier: .gregorian)
        london.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        let start = BreakReminderManager.countdownStart(
            anchor: date(2026, month, day - 1, 17, calendar: london), startMinutesOfDay: nine,
            at: date(2026, month, day, 9, 5, calendar: london), calendar: london
        )
        #expect(start == date(2026, month, day, 9, calendar: london))
    }
}
