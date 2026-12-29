//
//  ProblemLog.swift
//  Work Assistant
//

import Foundation
import os

private nonisolated let systemLog = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Work Assistant", category: "problems")

/// Prints a message and writes it to the macOS system log, where it can be read from an installed app.
/// It's stored in plain text, so never include the Slack token or a status.
nonisolated func logProblem(_ message: String) {
    print(message)
    systemLog.error("\(message, privacy: .public)")
}
