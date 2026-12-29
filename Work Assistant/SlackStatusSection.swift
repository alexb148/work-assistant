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
        PanelSection {
            Text("Slack")
                .accessibilityAddTraits(.isHeader)
        } rows: {
            if let current = manager.current {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(current.isBlank ? "Status" : current.name)
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    // No dot and dimmed while there's a problem, as the status may be out of date.
                    if manager.problem == nil {
                        PresenceDot(isAway: current.isAway)
                    }
                    Text(current.isAway ? "Away" : "Active")
                        .foregroundStyle(manager.problem == nil ? .primary : .secondary)
                }
                .frame(minHeight: 24)
                .accessibilityElement(children: .combine)
            } else if manager.hasToken, manager.problem == nil {
                Text("Waiting for Slack…")
                    .frame(minHeight: 24)
            }

            if let problem = manager.problem {
                Text("⚠️ \(problem)")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !manager.hasToken || manager.isRefused {
                HStack {
                    // With a problem, there may be a token that can't be read or was refused.
                    Text(manager.problem == nil ? "No token yet" : "Slack token")
                    Spacer(minLength: 8)
                    Button("Set Slack Token…") {
                        SlackTokenPrompt.run(manager: manager)
                    }
                }
                .frame(minHeight: 24)
            }

            Button {
                logMenu.open()
            } label: {
                HStack {
                    Text("Status logs")
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(PanelRowButtonStyle())
        }
    }
}

/// Green when active, hollow when away. The outline keeps it visible on any wallpaper.
/// Hidden from VoiceOver, as the text beside it says the same.
private struct PresenceDot: View {
    let isAway: Bool

    var body: some View {
        Circle()
            .fill(isAway ? .clear : Color(red: 0.1, green: 0.72, blue: 0.3))
            .strokeBorder(isAway ? AnyShapeStyle(.primary.opacity(0.6)) : AnyShapeStyle(.white), lineWidth: 1.5)
            .frame(width: 11, height: 11)
            // Centres it on the first line of text, rather than sitting it on the baseline.
            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4.5 }
            .accessibilityHidden(true)
    }
}

extension SlackStatus {
    /// e.g. "🍽️ Lunch", or "Active" or "Away" if no status is set.
    var name: String {
        guard !isBlank else { return isAway ? "Away" : "Active" }
        let symbol = Self.symbols[emoji]
        return text.isEmpty ? (symbol ?? emoji) : [symbol, text].compactMap { $0 }.joined(separator: " ")
    }

    /// Separate from the name, so the menu can shorten a long status without losing it.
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
