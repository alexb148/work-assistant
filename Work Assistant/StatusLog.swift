//
//  StatusLog.swift
//  Work Assistant
//

import Foundation

/// One row in the log: the full Slack state from `date` onwards.
struct LogEntry: Equatable {
    let date: Date
    let status: SlackStatus
    /// Set only when the change was found after a gap in checking. The change
    /// happened at some point between this and `date`.
    let lastChecked: Date?
}

/// The history of Slack status changes, kept as a small CSV file that other tools can read.
final class StatusLog {
    /// `FileManager`'s home folder is the app's container when sandboxed, so this asks the system
    /// for the real one. The entitlements file allows access to this folder only.
    static let defaultFile = URL(fileURLWithPath: String(cString: getpwuid(getuid()).pointee.pw_dir))
        .appendingPathComponent(".work-assistant", isDirectory: true)
        .appendingPathComponent("slack-status-log.csv")

    private static let header = "time,presence,emoji,text,last_checked"
    private static let daysKept = 7
    /// About two missed checks. A change found after longer than this has only an approximate time.
    private static let gapThreshold: TimeInterval = 150

    let file: URL
    private let lastCheckedFile: URL

    /// When Slack was last checked and any change safely logged. Kept in a file, so gaps are spotted
    /// after a quit or crash, and other tools can tell "no changes" from "the app wasn't running".
    private(set) var lastChecked: Date?

    /// Oldest first. Nil until the file has been read, so an unreadable log is never overwritten.
    private var loaded: [LogEntry]?
    var entries: [LogEntry] { loaded ?? [] }

    init(file: URL = StatusLog.defaultFile) {
        self.file = file
        lastCheckedFile = file.deletingLastPathComponent().appendingPathComponent("last-checked.txt")
        lastChecked = (try? String(contentsOf: lastCheckedFile, encoding: .utf8))
            .flatMap { Self.dateFormatter.date(from: $0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    /// Notes a successful check, adding a row if the status differs from the newest one. If this
    /// throws, the check doesn't count, so any change that wasn't saved is picked up by the next one.
    func record(_ status: SlackStatus, at date: Date) throws {
        let entries = try load()
        // The file keeps one row per line, so compare what would be stored.
        let status = SlackStatus(isAway: status.isAway, emoji: status.emoji, text: Self.singleLine(status.text))
        if entries.last?.status != status {
            // The newest row was a check too, in case the last check time is missing or out of date.
            let previousCheck = entries.last.map { max(lastChecked ?? $0.date, $0.date) }
            let gapStart = previousCheck.flatMap { date.timeIntervalSince($0) > Self.gapThreshold ? $0 : nil }
            try save(entries + [LogEntry(date: date, status: status, lastChecked: gapStart)])
        }
        try write(Self.dateFormatter.string(from: date), to: lastCheckedFile)
        lastChecked = date
    }

    /// Removes rows from before the last 7 full days. The newest row always stays: it's what the
    /// next check is compared with, so without it an old but unchanged status would be logged again.
    func purge(now: Date = Date()) throws {
        let entries = try load()
        let calendar = Calendar.current
        guard let cutoff = calendar.date(byAdding: .day, value: -Self.daysKept, to: calendar.startOfDay(for: now)) else { return }
        let kept = entries.dropLast().filter { $0.date >= cutoff } + entries.suffix(1)
        guard kept.count < entries.count else { return }
        try save(kept)
    }

    // MARK: - File

    private func load() throws -> [LogEntry] {
        if let loaded { return loaded }
        var entries: [LogEntry] = []
        do {
            let contents = try String(contentsOf: file, encoding: .utf8)
            let lines = contents.split(whereSeparator: \.isNewline).map(String.init).filter { $0 != Self.header }
            entries = lines.compactMap { Self.parse($0) }
            if entries.count < lines.count { try keepUnreadableCopy() }
        } catch CocoaError.fileReadNoSuchFile {
            // Nothing logged yet.
        }
        loaded = entries
        return entries
    }

    /// The next save drops lines that can't be read (e.g. after a spreadsheet re-saved the file), so keep a copy.
    private func keepUnreadableCopy() throws {
        let copy = file.deletingPathExtension().appendingPathExtension("unreadable.csv")
        logProblem("The Slack status log has unreadable lines. Keeping a copy at \(copy.path)")
        try Data(contentsOf: file).write(to: copy, options: .atomic)
    }

    private func save(_ entries: [LogEntry]) throws {
        let lines = [Self.header] + entries.map { Self.format($0) }
        try write(lines.joined(separator: "\n"), to: file)
        loaded = entries
    }

    /// Replaces the file in one step, so it can never be left half written.
    private func write(_ text: String, to file: URL) throws {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        try Data((text + "\n").utf8).write(to: file, options: .atomic)
    }

    // MARK: - CSV

    private static let dateFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = .autoupdatingCurrent
        return formatter
    }()

    private static func format(_ entry: LogEntry) -> String {
        [
            dateFormatter.string(from: entry.date),
            entry.status.isAway ? "away" : "active",
            quote(entry.status.emoji),
            quote(entry.status.text),
            entry.lastChecked.map(dateFormatter.string) ?? "",
        ].joined(separator: ",")
    }

    private static func parse(_ line: String) -> LogEntry? {
        let fields = splitCSV(line)
        guard fields.count == 5, let date = dateFormatter.date(from: fields[0]) else { return nil }
        return LogEntry(
            date: date,
            status: SlackStatus(isAway: fields[1] == "away", emoji: fields[2], text: fields[3]),
            lastChecked: dateFormatter.date(from: fields[4])
        )
    }

    private static func singleLine(_ value: String) -> String {
        value.split(whereSeparator: \.isNewline).joined(separator: " ")
    }

    private static func quote(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\"", with: "\"\"", options: .literal) + "\""
    }

    /// Splits on commas outside quotes. A doubled quote inside quotes means a literal quote.
    /// Works on scalars because a `Character` can merge a quote with a combining mark after it.
    private static func splitCSV(_ line: String) -> [String] {
        var fields = [String.UnicodeScalarView()]
        var inQuotes = false
        var previousWasClosingQuote = false
        for scalar in line.unicodeScalars {
            if scalar == "\"" {
                if previousWasClosingQuote { fields[fields.count - 1].append("\"") }
                previousWasClosingQuote = inQuotes
                inQuotes.toggle()
            } else {
                previousWasClosingQuote = false
                if scalar == ",", !inQuotes {
                    fields.append(String.UnicodeScalarView())
                } else {
                    fields[fields.count - 1].append(scalar)
                }
            }
        }
        return fields.map { String($0) }
    }
}
