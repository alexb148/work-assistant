import AppKit
import Testing

struct SlackLogMenuTests {
    private let temporary = TemporaryLog()
    /// Headings use the Mac's language, so the expected ones must too.
    private let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE d MMM"
        return formatter
    }()

    /// The menu's entry rows as "name|time".
    private func rows(_ items: [NSMenuItem]) -> [String] {
        items.compactMap { $0.attributedTitle?.string }.filter { $0.contains("\t") }
            .map { $0.replacingOccurrences(of: "\t", with: "|") }
    }

    private func items(for log: StatusLog) -> [NSMenuItem] {
        SlackLogMenu(manager: SlackStatusManager(log: log, refusedNotification: .silent)).makeMenu().items
    }

    @Test func listsNewestFirstWithDayHeadings() throws {
        let log = temporary.open()
        try log.record(.lunch, at: date(2026, 1, 5, 13, 2))
        try log.record(.lunchAway, at: date(2026, 1, 5, 13, 4))
        try log.record(.away, at: date(2026, 1, 5, 13, 6))
        try log.record(.active, at: date(2026, 1, 6, 9, 0))
        let items = items(for: log)
        #expect(rows(items) == ["Active|~09:00", "Status cleared · Away|13:06", "🍽️ Lunch · Away|13:04", "🍽️ Lunch|13:02"])
        #expect(items.filter(\.isSectionHeader).map(\.title) == [date(2026, 1, 6), date(2026, 1, 5)].map(dayFormatter.string))
    }

    @Test func showsTheLatestThirty() throws {
        let log = temporary.open()
        for index in 0..<40 { try log.record(.text("Status \(index)"), at: date(2026, 1, 5, 9, index)) }
        let rows = rows(items(for: log))
        #expect(rows.count == 30)
        #expect(rows.first == "Status 39|09:39")
        #expect(rows.last == "Status 10|09:10")
    }

    @Test func longStatusKeepsAwayAndTheFullTextOnHover() throws {
        let log = temporary.open()
        let text = String(repeating: "long ", count: 19) + "end"
        try log.record(SlackStatus(isAway: true, emoji: "", text: text), at: date(2026, 1, 5, 9))
        let row = try #require(items(for: log).first { $0.toolTip != nil })
        #expect(row.attributedTitle?.string.hasSuffix("… · Away\t09:00") == true)
        #expect(row.toolTip == text + " · Away")
    }

    @Test func emptyLogSaysSo() {
        let items = items(for: temporary.open())
        #expect(items.first?.title == "Nothing recorded yet")
        #expect(items.first { $0.title == "Show Log in Finder" }?.isEnabled == false)
        #expect(items.first { $0.title == "Check Now" }?.isEnabled == false)
    }

    @Test func opensOnTheLeftWhenTheRightWouldNotFit() {
        let screen = NSRect(x: 0, y: 0, width: 1500, height: 900)
        #expect(SlackLogMenu.menuX(width: 300, panel: NSRect(x: 900, y: 0, width: 240, height: 500), screen: screen) == 1132)
        #expect(SlackLogMenu.menuX(width: 300, panel: NSRect(x: 1250, y: 0, width: 240, height: 500), screen: screen) == 958)
    }

    @Test func unknownEmojiFallsBackToTextOrName() {
        #expect(SlackStatus(isAway: false, emoji: ":custom:", text: "Hi").label == "Hi")
        #expect(SlackStatus(isAway: true, emoji: ":custom:", text: "").label == ":custom: · Away")
    }
}
