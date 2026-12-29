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

                BreakReminderSection(manager: reminderManager)

                Divider()

                SlackStatusSection(manager: appDelegate.slackStatusManager, logMenu: appDelegate.slackLogMenu)

                Divider()

                HStack {
                    Toggle("Open at Login", isOn: $reminderManager.launchAtLogin)

                    Spacer()

                    Button("Quit") {
                        NSApplication.shared.terminate(nil)
                    }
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
}
