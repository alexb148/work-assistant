import Foundation
import Testing

/// Reminders with their own settings, clock, camera and mic state, and notification, so tests never use the real ones.
final class TestReminders {
    private let settings = MemoryDefaults()
    var isInCall = false
    /// One entry per reminder sent, saying whether it had sound.
    private(set) var sent: [Bool] = []

    /// Reads the settings afresh, as a relaunch would.
    func launch(at date: Date) -> BreakReminderManager {
        BreakReminderManager(
            defaults: settings,
            launchedAt: date,
            isCameraOrMicrophoneInUse: { [unowned self] in isInCall },
            notify: { [unowned self] in sent.append($0) }
        )
    }
}

/// Settings kept in memory, as a real store leaves a file behind in the user's Library.
private final class MemoryDefaults: UserDefaults {
    private var values: [String: Any] = [:]
    override func object(forKey key: String) -> Any? { values[key] }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func set(_ value: Int, forKey key: String) { values[key] = value }
    override func set(_ value: Bool, forKey key: String) { values[key] = value }
}

/// Uses the default settings: every 60 minutes, 9:00 to 17:00, Monday to Friday. 10 June 2026 is a Wednesday.
struct BreakReminderTests {
    private let reminders = TestReminders()

    private func wednesday(_ hour: Int, _ minute: Int = 0) -> Date { date(2026, 6, 10, hour, minute) }

    @Test func remindsWhenDueThenCountsAgain() {
        let manager = reminders.launch(at: wednesday(10))
        manager.tick(at: wednesday(10, 59))
        #expect(reminders.sent.isEmpty)
        manager.tick(at: wednesday(11))
        #expect(reminders.sent.count == 1)
        manager.tick(at: wednesday(11, 59))
        #expect(reminders.sent.count == 1)
        manager.tick(at: wednesday(12))
        #expect(reminders.sent.count == 2)
    }

    @Test func onlyRemindsDuringWorkingHours() {
        let manager = reminders.launch(at: wednesday(7))
        #expect(manager.countdownMessage(at: wednesday(8, 59)) == "Outside working hours")
        #expect(manager.countdownMessage(at: wednesday(9)) == nil)
        manager.tick(at: wednesday(8, 59))
        manager.tick(at: wednesday(9))
        #expect(reminders.sent.isEmpty)
        manager.tick(at: wednesday(17))
        #expect(reminders.sent.isEmpty)
        manager.tick(at: wednesday(16, 59))
        #expect(reminders.sent.count == 1)
    }

    @Test func onlyRemindsOnChosenDays() {
        let manager = reminders.launch(at: wednesday(7))
        let saturday = date(2026, 6, 13, 12)
        manager.tick(at: saturday)
        #expect(reminders.sent.isEmpty)
        #expect(manager.countdownMessage(at: saturday) == "Outside working hours")

        manager.toggleWeekday(7, isOn: true)
        manager.tick(at: saturday)
        #expect(reminders.sent.count == 1)
    }

    @Test func staysSilentWhenSwitchedOff() {
        let manager = reminders.launch(at: wednesday(10))
        manager.isEnabled = false
        manager.tick(at: wednesday(12))
        #expect(reminders.sent.isEmpty)
        #expect(manager.countdownMessage(at: wednesday(12)) == "Reminders off")
    }

    @Test func resetCountsFromNow() {
        let manager = reminders.launch(at: wednesday(10))
        manager.resetTimer(at: wednesday(10, 45))
        #expect(manager.countdownText(at: wednesday(10, 45)) == "1:00:00")
        manager.tick(at: wednesday(11, 44))
        #expect(reminders.sent.isEmpty)
        manager.tick(at: wednesday(11, 45))
        #expect(reminders.sent.count == 1)
    }

    @Test func waitsAMinuteAfterACall() {
        let manager = reminders.launch(at: wednesday(10))
        reminders.isInCall = true
        manager.tick(at: wednesday(11))
        manager.tick(at: wednesday(11, 20))
        reminders.isInCall = false
        manager.tick(at: wednesday(11, 20).addingTimeInterval(30))
        #expect(reminders.sent.isEmpty)
        manager.tick(at: wednesday(11, 21))
        #expect(reminders.sent.count == 1)
    }

    @Test func aCallThatEndsBeforeTheBreakIsDueDoesNotDelayIt() {
        let manager = reminders.launch(at: wednesday(10))
        reminders.isInCall = true
        manager.tick(at: wednesday(10, 59))
        reminders.isInCall = false
        manager.tick(at: wednesday(11))
        #expect(reminders.sent.count == 1)
    }

    @Test func aTestNotificationDoesNotRestartTheCountdown() {
        let manager = reminders.launch(at: wednesday(10))
        manager.sendBreakNotification()
        #expect(reminders.sent == [true])
        #expect(manager.countdownText(at: wednesday(10, 30)) == "30:00")
    }

    @Test func remembersSettings() {
        let manager = reminders.launch(at: wednesday(10))
        manager.isEnabled = false
        manager.intervalMinutes = 45
        manager.startMinutesOfDay = 10 * 60
        manager.endMinutesOfDay = 18 * 60
        manager.isSoundEnabled = false
        manager.enabledWeekdays = [2, 4]

        let relaunched = reminders.launch(at: wednesday(10))
        #expect(!relaunched.isEnabled)
        #expect(relaunched.intervalMinutes == 45)
        #expect(relaunched.startMinutesOfDay == 10 * 60)
        #expect(relaunched.endMinutesOfDay == 18 * 60)
        #expect(!relaunched.isSoundEnabled)
        #expect(relaunched.enabledWeekdays == [2, 4])
        relaunched.sendBreakNotification()
        #expect(reminders.sent == [false])
    }

    @Test func saysWhenItIsWaitingForACall() {
        let manager = reminders.launch(at: wednesday(10))
        #expect(manager.countdownMessage(at: wednesday(11)) == "Break due now")
        reminders.isInCall = true
        manager.tick(at: wednesday(11))
        #expect(manager.countdownMessage(at: wednesday(11)) == "Waiting for your call to end")
        reminders.isInCall = false
        manager.tick(at: wednesday(11, 1))
        #expect(manager.countdownMessage(at: wednesday(11, 1)) == nil)
    }

    @Test func saysWhenTheNextBreakWouldBeAfterWork() {
        let manager = reminders.launch(at: wednesday(10))
        manager.resetTimer(at: wednesday(15, 59))
        #expect(manager.countdownMessage(at: wednesday(16)) == nil)
        manager.resetTimer(at: wednesday(16))
        #expect(manager.countdownMessage(at: wednesday(16)) == "No more breaks today")
    }

    @Test func workingUntilMidnightDoesNotCountTomorrowsBreak() {
        let manager = reminders.launch(at: wednesday(10))
        manager.startMinutesOfDay = 0
        manager.endMinutesOfDay = 24 * 60
        manager.resetTimer(at: wednesday(22, 30))
        #expect(manager.countdownMessage(at: wednesday(23)) == nil)
        manager.tick(at: wednesday(23, 30))
        #expect(reminders.sent.count == 1)
        #expect(manager.countdownMessage(at: wednesday(23, 45)) == "No more breaks today")
    }

    @Test func movingTheStartPastTheEndMovesTheEnd() {
        let manager = reminders.launch(at: wednesday(10))
        manager.startMinutesOfDay = 12 * 60
        #expect(manager.endMinutesOfDay == 17 * 60)
        manager.startMinutesOfDay = 17 * 60
        #expect(manager.endMinutesOfDay == 22 * 60)
        manager.startMinutesOfDay = 23 * 60 + 30
        #expect(manager.endMinutesOfDay == 24 * 60)
        #expect(reminders.launch(at: wednesday(10)).endMinutesOfDay == 24 * 60)
    }

    @Test func repairsASavedEndBeforeTheStart() {
        let manager = reminders.launch(at: wednesday(10))
        manager.startMinutesOfDay = 10 * 60
        manager.endMinutesOfDay = 9 * 60
        let relaunched = reminders.launch(at: wednesday(10))
        #expect(relaunched.endMinutesOfDay == 18 * 60)

        // The repair is saved, so the old end can't come back once the start is earlier.
        relaunched.startMinutesOfDay = 8 * 60
        #expect(reminders.launch(at: wednesday(10)).endMinutesOfDay == 18 * 60)
    }

    @Test func onlyOffersEndTimesAfterTheStart() {
        #expect(BreakReminderManager.endTimes(after: 22 * 60).map(BreakReminderManager.timeLabel) == ["22:30", "23:00", "23:30", "24:00"])
        #expect(BreakReminderManager.endTimes(after: BreakReminderManager.startTimes.last!) == [24 * 60])
        #expect(BreakReminderManager.timeLabel(9 * 60 + 30) == "09:30")
    }
}
