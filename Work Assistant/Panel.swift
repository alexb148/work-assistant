//
//  Panel.swift
//  Work Assistant
//

import SwiftUI

/// Everything shown when the menu bar icon is clicked.
struct Panel: View {
    @ObservedObject var reminderManager: BreakReminderManager
    let slackStatusManager: SlackStatusManager
    let slackLogMenu: SlackLogMenu

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            AppHeader()

            Divider()

            BreakReminderSection(manager: reminderManager)

            Divider()

            SlackStatusSection(manager: slackStatusManager, logMenu: slackLogMenu)

            Divider()

            PanelSection {
                Text("Developer")
                    .accessibilityAddTraits(.isHeader)
            } rows: {
                Button {
                    reminderManager.sendBreakNotification()
                } label: {
                    Text("Send test notification")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(PanelRowButtonStyle())
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                PanelSwitch(title: "Open at Login", isOn: $reminderManager.launchAtLogin)

                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    HStack {
                        Text("Quit Work Assistant")
                        Spacer()
                        Text("⌘Q")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                }
                .buttonStyle(PanelRowButtonStyle())
                .keyboardShortcut("q")
            }
        }
        .padding(16)
        .frame(width: 280)
        .onAppear {
            reminderManager.refreshLaunchAtLogin()
        }
    }
}
