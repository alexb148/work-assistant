//
//  Work_AssistantApp.swift
//  Work Assistant
//
//  Created by Alex on 08/07/2026.
//

import SwiftUI
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    let slackStatusManager = SlackStatusManager()
    private(set) lazy var slackLogMenu = SlackLogMenu(manager: slackStatusManager)

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        UNUserNotificationCenter.current().delegate = self
        slackStatusManager.start()
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}

@main
struct Work_AssistantApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var reminderManager = BreakReminderManager()

    var body: some Scene {
        MenuBarExtra("Break", systemImage: "cup.and.saucer.fill") {

            VStack(alignment: .leading, spacing: 10) {

                AppHeader()

                Divider()

                HStack {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(reminderManager.statusText(at: context.date))
                            .monospacedDigit()
                    }

                    Spacer()

                    Button("Reset") {
                        reminderManager.resetTimer()
                    }
                }

                Divider()

                Toggle("Enabled", isOn: $reminderManager.isEnabled)
                Toggle("Sound", isOn: $reminderManager.isSoundEnabled)
                Toggle("Open at Login", isOn: $reminderManager.launchAtLogin)

                Divider()

                // A Grid keeps the labels in one column and the pickers in another,
                // so all three controls line up and share the same width.
                Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                    GridRow {
                        Text("Every")
                        Picker("", selection: $reminderManager.intervalMinutes) {
                            Text("30 minutes").tag(30)
                            Text("45 minutes").tag(45)
                            Text("60 minutes").tag(60)
                            Text("90 minutes").tag(90)
                        }
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                        .gridColumnAlignment(.leading)
                    }

                    GridRow {
                        Text("Start")
                        Picker("", selection: $reminderManager.startMinutesOfDay) {
                            ForEach(Array(stride(from: 0, to: 24 * 60, by: 30)), id: \.self) { minutes in
                                Text(timeLabel(minutesOfDay: minutes)).tag(minutes)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                    }

                    GridRow {
                        Text("End")
                        Picker("", selection: $reminderManager.endMinutesOfDay) {
                            ForEach(Array(stride(from: 0, to: 24 * 60, by: 30)), id: \.self) { minutes in
                                Text(timeLabel(minutesOfDay: minutes)).tag(minutes)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                    }
                }

                Divider()

                Text("Days")
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 4) {
                    ForEach(BreakReminderManager.orderedWeekdays, id: \.self) { weekday in
                        Toggle(
                            BreakReminderManager.weekdayLabel(weekday),
                            isOn: Binding(
                                get: { reminderManager.enabledWeekdays.contains(weekday) },
                                set: { reminderManager.toggleWeekday(weekday, isOn: $0) }
                            )
                        )
                    }
                }

                Divider()

                SlackStatusSection(manager: appDelegate.slackStatusManager, logMenu: appDelegate.slackLogMenu)

                Divider()

                Button("Send Test Notification") {
                    reminderManager.sendBreakNotification()
                }

                Button("Quit") {
                    NSApplication.shared.terminate(nil)
                }
            }
            .padding()
            .frame(width: 240)
            .onAppear {
                reminderManager.refreshLaunchAtLogin()
            }

        }
        .menuBarExtraStyle(.window)
    }

    private func timeLabel(minutesOfDay: Int) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        var components = DateComponents()
        components.hour = minutesOfDay / 60
        components.minute = minutesOfDay % 60
        let date = Calendar.current.date(from: components) ?? Date()
        return formatter.string(from: date)
    }
}
