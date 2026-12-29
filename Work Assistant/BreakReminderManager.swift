//
//  BreakReminderManager.swift
//  Work Assistant
//

import Foundation
import UserNotifications
import Combine
import ServiceManagement

@MainActor
final class BreakReminderManager: ObservableObject {

    @Published var isEnabled: Bool {
        didSet { UserDefaults.standard.set(isEnabled, forKey: Keys.isEnabled) }
    }
    @Published var intervalMinutes: Int {
        didSet { UserDefaults.standard.set(intervalMinutes, forKey: Keys.intervalMinutes) }
    }
    /// Minutes since midnight, in 30-minute steps (e.g. 9:30am = 570).
    @Published var startMinutesOfDay: Int {
        didSet { UserDefaults.standard.set(startMinutesOfDay, forKey: Keys.startMinutesOfDay) }
    }
    @Published var endMinutesOfDay: Int {
        didSet { UserDefaults.standard.set(endMinutesOfDay, forKey: Keys.endMinutesOfDay) }
    }
    @Published var isSoundEnabled: Bool {
        didSet { UserDefaults.standard.set(isSoundEnabled, forKey: Keys.isSoundEnabled) }
    }
    /// Weekdays reminders may fire on, as `Calendar` weekday numbers (1 = Sunday ... 7 = Saturday).
    @Published var enabledWeekdays: Set<Int> {
        didSet { UserDefaults.standard.set(Array(enabledWeekdays).sorted(), forKey: Keys.enabledWeekdays) }
    }
    /// Mirrors the app's registration as a macOS login item (System Settings > General > Login Items).
    @Published var launchAtLogin: Bool {
        didSet {
            guard launchAtLogin != Self.isRegisteredAsLoginItem() else { return }
            setLaunchAtLogin(launchAtLogin)
        }
    }

    private var timer: Timer?
    private let appLaunchDate = Date()

    /// The countdown resets to "now" only when a notification is actually sent.
    private var anchorDate: Date

    /// Set once a notification becomes due; tracks the most recent moment the
    /// camera/mic were seen active so we can require a clear minute before sending.
    private var lastBusyObservedAt: Date?

    private enum Keys {
        static let isEnabled = "isEnabled"
        static let intervalMinutes = "intervalMinutes"
        static let startMinutesOfDay = "startMinutesOfDay"
        static let endMinutesOfDay = "endMinutesOfDay"
        static let isSoundEnabled = "isSoundEnabled"
        static let enabledWeekdays = "enabledWeekdays"
    }

    /// Weekday numbers in display order, starting from the user's first day of the week.
    static var orderedWeekdays: [Int] {
        let first = Calendar.current.firstWeekday
        return (0..<7).map { ((first - 1 + $0) % 7) + 1 }
    }

    static func weekdayLabel(_ weekday: Int) -> String {
        let symbols = Calendar.current.shortWeekdaySymbols
        return symbols[(weekday - 1) % symbols.count]
    }

    init() {
        let defaults = UserDefaults.standard
        self.isEnabled = defaults.object(forKey: Keys.isEnabled) as? Bool ?? true
        self.intervalMinutes = defaults.object(forKey: Keys.intervalMinutes) as? Int ?? 60
        let startMinutesOfDay = defaults.object(forKey: Keys.startMinutesOfDay) as? Int ?? 9 * 60
        self.startMinutesOfDay = startMinutesOfDay
        self.endMinutesOfDay = defaults.object(forKey: Keys.endMinutesOfDay) as? Int ?? 17 * 60
        self.isSoundEnabled = defaults.object(forKey: Keys.isSoundEnabled) as? Bool ?? true
        // Default to Monday-Friday, matching the previous hard-coded behaviour.
        if let stored = defaults.object(forKey: Keys.enabledWeekdays) as? [Int] {
            self.enabledWeekdays = Set(stored)
        } else {
            self.enabledWeekdays = Set(2...6)
        }
        self.launchAtLogin = Self.isRegisteredAsLoginItem()

        // Anchor the first countdown to whichever is more recent: app launch,
        // or the start of today's working window. This means a fresh launch
        // mid-day counts from "now", while an app left running since before
        // the window opened aligns to the window's start instead of firing
        // an overdue notification the instant the window begins.
        self.anchorDate = max(appLaunchDate, Self.mostRecentStartOccurrence(before: appLaunchDate, startMinutesOfDay: startMinutesOfDay))

        requestAuthorization()
        startTimer()
    }

    /// When the next break notification is due, based on the current anchor and interval.
    var nextNotificationDate: Date {
        anchorDate.addingTimeInterval(Double(intervalMinutes * 60))
    }

    func toggleWeekday(_ weekday: Int, isOn: Bool) {
        if isOn {
            enabledWeekdays.insert(weekday)
        } else {
            enabledWeekdays.remove(weekday)
        }
    }

    private static func isRegisteredAsLoginItem() -> Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// Registers/unregisters the app with the macOS login-items service. On failure the
    /// published flag is put back in sync with the system's actual state.
    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            print("Failed to update login item: \(error)")
            let actual = Self.isRegisteredAsLoginItem()
            if launchAtLogin != actual {
                launchAtLogin = actual
            }
        }
    }

    /// Re-reads the system login-item state, in case the user changed it in System Settings.
    func refreshLaunchAtLogin() {
        let actual = Self.isRegisteredAsLoginItem()
        if launchAtLogin != actual {
            launchAtLogin = actual
        }
    }

    /// Restarts the countdown from now, as if a notification had just been sent.
    func resetTimer() {
        anchorDate = Date()
        lastBusyObservedAt = nil
    }

    /// A human-readable countdown (or status) for display in the menu.
    func statusText(at date: Date = Date()) -> String {
        guard isEnabled else { return "Reminders off" }
        guard !enabledWeekdays.isEmpty else { return "No days selected" }
        guard isWithinWorkingHours(date) else { return "Outside working hours" }

        let remaining = nextNotificationDate.timeIntervalSince(date)
        guard remaining > 0 else { return "Due now" }
        return Self.format(remaining)
    }

    private static func format(_ interval: TimeInterval) -> String {
        let totalSeconds = Int(interval.rounded())
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }

    func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error {
                print("Notification authorization error: \(error)")
            }
        }
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tick()
            }
        }
    }

    private func tick() {
        let now = Date()
        guard isEnabled, isWithinWorkingHours(now) else {
            lastBusyObservedAt = nil
            return
        }

        let dueDate = anchorDate.addingTimeInterval(Double(intervalMinutes * 60))
        guard now >= dueDate else { return }

        guard !SystemActivityMonitor.isCameraOrMicrophoneInUse() else {
            lastBusyObservedAt = now
            return
        }

        // A notification became due while the camera/mic were active: hold off
        // until they've been clear for a full minute before sending.
        if let lastBusy = lastBusyObservedAt, now.timeIntervalSince(lastBusy) < 60 {
            return
        }

        sendBreakNotification()
        anchorDate = now
        lastBusyObservedAt = nil
    }

    private func isWithinWorkingHours(_ date: Date) -> Bool {
        let calendar = Calendar.current
        let weekday = calendar.component(.weekday, from: date) // 1 = Sunday ... 7 = Saturday
        guard enabledWeekdays.contains(weekday) else { return false }

        let minutesOfDay = Self.minutesOfDay(for: date, calendar: calendar)
        return minutesOfDay >= startMinutesOfDay && minutesOfDay < endMinutesOfDay
    }

    private static func minutesOfDay(for date: Date, calendar: Calendar) -> Int {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }

    /// The most recent past moment the working window started: today's start time
    /// if it has already passed, otherwise yesterday's.
    private static func mostRecentStartOccurrence(before date: Date, startMinutesOfDay: Int) -> Date {
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: date).addingTimeInterval(Double(startMinutesOfDay * 60))
        return todayStart <= date ? todayStart : todayStart.addingTimeInterval(-24 * 60 * 60)
    }

    func sendBreakNotification() {
        let content = UNMutableNotificationContent()
        content.title = "Time for a break"
        content.body = "You've been at it a while — stand up, stretch, look away from the screen."
        content.sound = isSoundEnabled ? .default : nil

        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                print("Failed to schedule notification: \(error)")
            }
        }
    }
}
