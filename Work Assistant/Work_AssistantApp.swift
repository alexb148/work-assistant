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
        MenuBarExtra("Work Assistant", systemImage: "cup.and.saucer.fill") {
            Panel(
                reminderManager: reminderManager,
                slackStatusManager: appDelegate.slackStatusManager,
                slackLogMenu: appDelegate.slackLogMenu
            )
        }
        .menuBarExtraStyle(.window)
    }
}
