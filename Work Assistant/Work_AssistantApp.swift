//
//  Work_AssistantApp.swift
//  Work Assistant
//
//  Created by Alex on 08/07/2026.
//

import SwiftUI
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    let reminderManager = BreakReminderManager()
    let slackStatusManager = SlackStatusManager()
    private(set) lazy var slackLogMenu = SlackLogMenu(manager: slackStatusManager)

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        UNUserNotificationCenter.current().delegate = self
        reminderManager.start()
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

    var body: some Scene {
        MenuBarExtra("Work Assistant", systemImage: "cup.and.saucer.fill") {
            Panel(
                reminderManager: appDelegate.reminderManager,
                slackStatusManager: appDelegate.slackStatusManager,
                slackLogMenu: appDelegate.slackLogMenu
            )
        }
        .menuBarExtraStyle(.window)
    }
}
