//
//  SlackStatusSection.swift
//  Work Assistant
//

import SwiftUI

/// The Slack part of the menu bar panel.
struct SlackStatusSection: View {
    @ObservedObject var manager: SlackStatusManager
    let logMenu: SlackLogMenu

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Slack")
                .foregroundStyle(.secondary)

            if let statusText {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    // Not while there's a problem, as the status may be out of date.
                    if let current = manager.current, manager.problem == nil {
                        PresenceDot(isAway: current.isAway)
                    }
                    Text(statusText)
                        .lineLimit(2)
                }
            }

            if let problem = manager.problem {
                Text("⚠️ \(problem)")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !manager.hasToken || manager.isRefused {
                Button("Set Slack Token…") {
                    SlackTokenPrompt.run(manager: manager)
                }
            }

            Button {
                logMenu.open()
            } label: {
                HStack {
                    Text("Slack Status Logs")
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    /// Nil when only the problem is worth showing.
    private var statusText: String? {
        if let current = manager.current { return current.label }
        guard manager.problem == nil else { return nil }
        return manager.hasToken ? "Waiting for Slack…" : "No Slack token yet"
    }
}

/// Green when active, hollow when away. Hidden from VoiceOver, as the text says when it's away.
private struct PresenceDot: View {
    let isAway: Bool

    var body: some View {
        Circle()
            .strokeBorder(isAway ? AnyShapeStyle(.secondary) : AnyShapeStyle(.green), lineWidth: isAway ? 1.5 : 4)
            .frame(width: 8, height: 8)
            // Centres it on the first line of text, rather than sitting it on the baseline.
            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4.5 }
            .accessibilityHidden(true)
    }
}

extension SlackStatus {
    /// e.g. "🍽️ Lunch", "🍽️ Lunch · Away", "Active" or "Away".
    var label: String { name + (isBlank ? "" : awaySuffix) }

    /// The label without "· Away", so the menu can shorten a long status without losing it.
    var name: String {
        guard !isBlank else { return isAway ? "Away" : "Active" }
        let symbol = Self.symbols[emoji]
        return text.isEmpty ? (symbol ?? emoji) : [symbol, text].compactMap { $0 }.joined(separator: " ")
    }

    var awaySuffix: String { isAway ? " · Away" : "" }

    /// Slack sends emoji as names. Ones not listed here are left out if the status has text.
    private static let symbols: [String: String] = [
        ":spiral_calendar_pad:": "🗓️", ":calendar:": "📅", ":date:": "📅",
        ":phone:": "☎️", ":telephone:": "☎️", ":telephone_receiver:": "📞",
        ":headphones:": "🎧", ":video_camera:": "📹", ":movie_camera:": "🎥",
        ":knife_fork_plate:": "🍽️", ":fork_and_knife:": "🍴", ":sandwich:": "🥪",
        ":hamburger:": "🍔", ":pizza:": "🍕", ":green_salad:": "🥗",
        ":coffee:": "☕️", ":tea:": "🍵", ":palm_tree:": "🌴", ":bus:": "🚌",
        ":house_with_garden:": "🏡", ":face_with_thermometer:": "🤒",
        ":no_entry:": "⛔️", ":speech_balloon:": "💬",
    ]
}

enum SlackTokenPrompt {
    static func run(manager: SlackStatusManager) {
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.placeholderString = "\(TokenStore.prefix)…"

        let alert = NSAlert()
        alert.messageText = "Paste your Slack user token"
        alert.informativeText = "It starts with \(TokenStore.prefix) and is kept in your Mac's Keychain."
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field

        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let token = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard token.hasPrefix(TokenStore.prefix) else {
            showError("That doesn't look like a Slack user token. It should start with \(TokenStore.prefix).")
            return
        }
        do {
            try manager.setToken(token)
        } catch {
            showError("The token couldn't be saved to the Keychain: \(error.localizedDescription)")
        }
    }

    private static func showError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.runModal()
    }
}
