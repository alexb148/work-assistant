import Foundation
import Testing

struct WeekdayTests {
    /// Tuesday and Thursday share an initial, as do Saturday and Sunday, so the full names must match up.
    @Test func initialsAndNamesMatchTheWeekday() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_GB")
        #expect((1...7).map { BreakReminderManager.weekdayInitial($0, calendar: calendar) } == ["S", "M", "T", "W", "T", "F", "S"])
        #expect((1...7).map { BreakReminderManager.weekdayName($0, calendar: calendar) }
            == ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"])
    }
}
