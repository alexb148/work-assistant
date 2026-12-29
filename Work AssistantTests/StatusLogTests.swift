import Foundation
import Testing

struct StatusLogTests {
    private let temporary = TemporaryLog()
    private let now = date(2026, 6, 10, 12)

    @Test func writesOneRowPerChange() throws {
        let log = temporary.open()
        for status in [SlackStatus.active, .active, .lunch, .lunch, .lunchAway, .active] {
            try log.record(status, at: now)
        }
        #expect(log.entries.map(\.status) == [.active, .lunch, .lunchAway, .active])
    }

    @Test func addsNothingAfterRelaunchWithTheSameStatus() throws {
        try temporary.open().record(.lunch, at: now)
        let log = temporary.open()
        try log.record(.lunch, at: now.addingTimeInterval(9000))
        #expect(log.entries.count == 1)
    }

    @Test func fileFormatIsStable() throws {
        let log = temporary.open()
        try log.record(.lunchAway, at: now)
        try log.record(.active, at: now.addingTimeInterval(3600))
        let lines = try temporary.contents().split(separator: "\n")
        #expect(lines[0] == "time,presence,emoji,text,last_checked")
        #expect(lines[1].hasSuffix(#",away,":knife_fork_plate:","Lunch","#))
        #expect(lines[2].contains(#",active,"","",20"#))
    }

    // MARK: - Gaps

    @Test func changeWithinTwoMissedChecksHasAnExactTime() throws {
        let log = temporary.open()
        try log.record(.active, at: now)
        try log.record(.lunch, at: now.addingTimeInterval(150))
        #expect(log.entries.last?.lastChecked == nil)
    }

    @Test func changeAfterAGapIsMarkedWithTheLastCheck() throws {
        let log = temporary.open()
        try log.record(.active, at: now)
        try log.record(.active, at: now.addingTimeInterval(60))
        let relaunched = temporary.open()
        try relaunched.record(.lunch, at: now.addingTimeInterval(3600))
        #expect(relaunched.entries.last?.lastChecked == now.addingTimeInterval(60))
    }

    @Test func missingLastCheckFallsBackToTheNewestRow() throws {
        try temporary.open().record(.active, at: now)
        try FileManager.default.removeItem(at: temporary.lastCheckedFile)
        let log = temporary.open()
        try log.record(.lunch, at: now.addingTimeInterval(3600))
        #expect(log.entries.last?.lastChecked == now)
    }

    @Test func outdatedLastCheckNeverPredatesTheNewestRow() throws {
        try temporary.open().record(.active, at: now)
        let outdated = try Data(contentsOf: temporary.lastCheckedFile)
        try temporary.open().record(.lunch, at: now.addingTimeInterval(3600))
        try outdated.write(to: temporary.lastCheckedFile)   // as if the app quit before updating it

        let log = temporary.open()
        try log.record(.active, at: now.addingTimeInterval(3660))
        try log.record(.away, at: now.addingTimeInterval(9000))
        #expect(log.entries.map(\.lastChecked) == [nil, now, nil, now.addingTimeInterval(3660)])
    }

    @Test func firstRowIsNeverMarkedAsAGap() throws {
        try temporary.open().record(.active, at: now)
        try FileManager.default.removeItem(at: temporary.file)
        let log = temporary.open()
        try log.record(.lunch, at: now.addingTimeInterval(3600))
        #expect(log.entries.map(\.lastChecked) == [nil])
    }

    @Test func lastCheckIsSavedEvenWhenNothingChanged() throws {
        let log = temporary.open()
        try log.record(.active, at: now)
        try log.record(.active, at: now.addingTimeInterval(60))
        #expect(temporary.open().lastChecked == now.addingTimeInterval(60))
    }

    // MARK: - Failures

    @Test func failedWriteIsRetried() throws {
        let log = temporary.open()
        try log.record(.active, at: now)
        temporary.setFolderWritable(false)
        #expect(throws: (any Error).self) { try log.record(.lunch, at: now.addingTimeInterval(60)) }
        #expect(log.entries.count == 1)
        #expect(log.lastChecked == now)

        temporary.setFolderWritable(true)
        try log.record(.lunch, at: now.addingTimeInterval(120))
        #expect(temporary.open().lastChecked == now.addingTimeInterval(120))
        #expect(try temporary.contents().contains("Lunch"))
    }

    @Test func logThatCannotBeReadIsNotOverwritten() throws {
        try temporary.write("history")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: temporary.file.path)
        #expect(throws: (any Error).self) { try temporary.open().record(.lunch, at: now) }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.file.path)
        #expect(try temporary.contents() == "history")
    }

    @Test func unreadableLinesAreKeptInACopy() throws {
        let original = """
        time,presence,emoji,text,last_checked
        29/12/2026 13:02,active,,Lunch,
        2026-06-09T13:02:10Z,away,"","Fine",

        """
        try temporary.write(original)
        let log = temporary.open()
        try log.record(.lunch, at: now)
        #expect(log.entries.map(\.status.text) == ["Fine", "Lunch"])
        let copy = temporary.folder.appendingPathComponent("slack-status-log.unreadable.csv")
        #expect(try String(contentsOf: copy, encoding: .utf8) == original)
    }

    // MARK: - Text

    @Test(arguments: [
        "a, b", "\"", "He said \"\"hi\"\"", "👩🏽‍💻 🇬🇧", "\u{FE0F}x", "\u{200D}", "\u{0301}abc", "a\"\u{0301},b",
    ])
    func unusualTextSurvivesARelaunch(_ text: String) throws {
        try temporary.open().record(.text(text), at: now)
        let log = temporary.open()
        try log.record(.text(text), at: now)
        #expect(log.entries.count == 1)
        #expect(log.entries.first.map { Array($0.status.text.unicodeScalars) } == Array(text.unicodeScalars))
    }

    @Test func lineBreaksBecomeSpacesWithoutRepeating() throws {
        let log = temporary.open()
        try log.record(.text("one\r\ntwo"), at: now)
        try log.record(.text("one\r\ntwo"), at: now)
        #expect(log.entries.map(\.status.text) == ["one two"])
    }

    // MARK: - Purging

    @Test func purgeKeepsTodayAndTheLastSevenFullDays() throws {
        let log = temporary.open()
        try log.record(.text("too old"), at: date(2026, 6, 2, 23, 59))
        try log.record(.text("just kept"), at: date(2026, 6, 3))
        try log.record(.text("today"), at: now)
        try log.purge(now: now)
        #expect(log.entries.map(\.status.text) == ["just kept", "today"])
        #expect(try !temporary.contents().contains("too old"))
    }

    @Test func purgeAlwaysKeepsTheNewestRow() throws {
        let log = temporary.open()
        try log.record(.active, at: date(2026, 1, 1))
        try log.record(.lunch, at: date(2026, 1, 2))
        try log.purge(now: now)
        #expect(log.entries.map(\.status) == [.lunch])
    }

    @Test func purgeWithoutALogCreatesNothing() throws {
        try temporary.open().purge(now: now)
        #expect(!FileManager.default.fileExists(atPath: temporary.folder.path))
    }
}
