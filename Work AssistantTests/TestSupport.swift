import Foundation

/// A log in its own temporary folder, so tests never touch the real one.
final class TemporaryLog {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("WorkAssistantTests-\(UUID().uuidString)")
    var file: URL { folder.appendingPathComponent("slack-status-log.csv") }
    var lastCheckedFile: URL { folder.appendingPathComponent("last-checked.txt") }

    deinit {
        setFolderWritable(true)
        try? FileManager.default.removeItem(at: folder)
    }

    /// Each call reads the file afresh, as a relaunch would.
    func open() -> StatusLog { StatusLog(file: file) }

    func contents() throws -> String { try String(contentsOf: file, encoding: .utf8) }

    func write(_ text: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try text.write(to: file, atomically: true, encoding: .utf8)
    }

    nonisolated func setFolderWritable(_ isWritable: Bool) {
        try? FileManager.default.setAttributes([.posixPermissions: isWritable ? 0o700 : 0o500], ofItemAtPath: folder.path)
    }
}

extension SlackStatus {
    static let active = SlackStatus(isAway: false, emoji: "", text: "")
    static let away = SlackStatus(isAway: true, emoji: "", text: "")
    static let lunch = SlackStatus(isAway: false, emoji: ":knife_fork_plate:", text: "Lunch")
    static let lunchAway = SlackStatus(isAway: true, emoji: ":knife_fork_plate:", text: "Lunch")

    static func text(_ text: String) -> SlackStatus { SlackStatus(isAway: false, emoji: "", text: text) }
}

extension RefusedNotification {
    static let silent = RefusedNotification(send: { _ in }, remove: {})
}

/// A local date and time, so tests don't depend on the Mac's time zone.
func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, calendar: Calendar = .current) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}
