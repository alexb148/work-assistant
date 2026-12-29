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
        didSet { defaults.set(isEnabled, forKey: Keys.isEnabled) }
    }
    @Published var intervalMinutes: Int {
        didSet { defaults.set(intervalMinutes, forKey: Keys.intervalMinutes) }
    }
    /// Minutes since midnight, in 30-minute steps (e.g. 9:30am = 570).
    @Published var startMinutesOfDay: Int {
        didSet {
            defaults.set(startMinutesOfDay, forKey: Keys.startMinutesOfDay)
            if endMinutesOfDay <= startMinutesOfDay {
                endMinutesOfDay = Self.end(after: startMinutesOfDay, length: endMinutesOfDay - oldValue)
            }
        }
    }
    /// Always later than the start. 1440 is midnight at the end of the day.
    @Published var endMinutesOfDay: Int {
        didSet { defaults.set(endMinutesOfDay, forKey: Keys.endMinutesOfDay) }
    }
    @Published var isSoundEnabled: Bool {
        didSet { defaults.set(isSoundEnabled, forKey: Keys.isSoundEnabled) }
    }
    /// Weekdays reminders may fire on, as `Calendar` weekday numbers (1 = Sunday ... 7 = Saturday).
    @Published var enabledWeekdays: Set<Int> {
        didSet { defaults.set(Array(enabledWeekdays).sorted(), forKey: Keys.enabledWeekdays) }
    }
    /// Mirrors the app's registration as a macOS login item (System Settings > General > Login Items).
    @Published var launchAtLogin: Bool {
        didSet {
            guard launchAtLogin != Self.isRegisteredAsLoginItem() else { return }
            setLaunchAtLogin(launchAtLogin)
        }
    }

    private let defaults: UserDefaults
    private let isCameraOrMicrophoneInUse: @MainActor () -> Bool
    private let notify: @MainActor (_ hasSound: Bool) -> Void
    private var timer: Timer?

    /// When the last notification was sent or the timer was reset. Starts at launch.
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

    static let minutesInDay = 24 * 60

    /// Every start time that can be chosen.
    static let startTimes = Array(stride(from: 0, to: minutesInDay, by: 30))

    /// Every end time that can be chosen for a start time.
    static func endTimes(after start: Int) -> [Int] {
        Array(stride(from: start + 30, through: minutesInDay, by: 30))
    }

    /// The end of a working day of this length, or midnight if it would run past it.
    private static func end(after start: Int, length: Int) -> Int {
        min(start + length, minutesInDay)
    }

    /// e.g. "09:30". Doesn't use a date formatter, as the panel needs dozens of these each time it redraws.
    static func timeLabel(_ minutesOfDay: Int) -> String {
        String(format: "%02d:%02d", minutesOfDay / 60, minutesOfDay % 60)
    }

    /// Weekday numbers in display order, starting from the user's first day of the week.
    static var orderedWeekdays: [Int] {
        let first = Calendar.current.firstWeekday
        return (0..<7).map { ((first - 1 + $0) % 7) + 1 }
    }

    /// e.g. "M"
    static func weekdayInitial(_ weekday: Int, calendar: Calendar = .current) -> String {
        calendar.veryShortStandaloneWeekdaySymbols[weekday - 1]
    }

    /// e.g. "Monday"
    static func weekdayName(_ weekday: Int, calendar: Calendar = .current) -> String {
        calendar.standaloneWeekdaySymbols[weekday - 1]
    }

    /// Tests pass their own settings, launch time, camera and mic state, and notification. The app uses the real ones.
    init(
        defaults: UserDefaults = .standard,
        launchedAt: Date = Date(),
        isCameraOrMicrophoneInUse: @escaping @MainActor () -> Bool = SystemActivityMonitor.isCameraOrMicrophoneInUse,
        notify: @escaping @MainActor (_ hasSound: Bool) -> Void = BreakReminderManager.sendNotification
    ) {
        self.defaults = defaults
        self.anchorDate = launchedAt
        self.isCameraOrMicrophoneInUse = isCameraOrMicrophoneInUse
        self.notify = notify
        self.isEnabled = defaults.object(forKey: Keys.isEnabled) as? Bool ?? true
        self.intervalMinutes = defaults.object(forKey: Keys.intervalMinutes) as? Int ?? 60
        let start = defaults.object(forKey: Keys.startMinutesOfDay) as? Int ?? 9 * 60
        let end = defaults.object(forKey: Keys.endMinutesOfDay) as? Int ?? 17 * 60
        self.startMinutesOfDay = start
        // Versions before 1.3.0 let the end be set before the start.
        self.endMinutesOfDay = end > start ? end : Self.end(after: start, length: 8 * 60)
        self.isSoundEnabled = defaults.object(forKey: Keys.isSoundEnabled) as? Bool ?? true
        // Default to Monday-Friday, matching the previous hard-coded behaviour.
        if let stored = defaults.object(forKey: Keys.enabledWeekdays) as? [Int] {
            self.enabledWeekdays = Set(stored)
        } else {
            self.enabledWeekdays = Set(2...6)
        }
        self.launchAtLogin = Self.isRegisteredAsLoginItem()
        if endMinutesOfDay != end { defaults.set(endMinutesOfDay, forKey: Keys.endMinutesOfDay) }
    }

    /// Called once at app launch.
    func start() {
        requestAuthorization()
        startTimer()
    }

    /// When the next break notification is due, based on the current anchor and interval.
    func nextNotificationDate(at date: Date) -> Date {
        Self.countdownStart(anchor: anchorDate, startMinutesOfDay: startMinutesOfDay, at: date)
            .addingTimeInterval(Double(intervalMinutes * 60))
    }

    /// Whichever is later: the anchor, or the start of the day's working window. This means a fresh
    /// launch mid-day counts from "now", while an app left running since before the window opened
    /// counts from the window's start instead of being overdue the instant it begins.
    static func countdownStart(
        anchor: Date, startMinutesOfDay: Int, at date: Date, calendar: Calendar = .current
    ) -> Date {
        let windowStart = calendar.date(
            bySettingHour: startMinutesOfDay / 60, minute: startMinutesOfDay % 60, second: 0, of: date
        )
        return max(anchor, windowStart ?? anchor)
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
            logProblem("Failed to update login item: \(error)")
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
    func resetTimer(at date: Date = Date()) {
        anchorDate = date
        lastBusyObservedAt = nil
    }

    /// What to show in the menu instead of a countdown. Nil when there's time left to count down.
    func countdownMessage(at date: Date) -> String? {
        guard isEnabled else { return "Reminders off" }
        guard !enabledWeekdays.isEmpty else { return "No days selected" }
        guard isWithinWorkingHours(date) else { return "Outside working hours" }
        let next = nextNotificationDate(at: date)
        guard next > date else { return lastBusyObservedAt == nil ? "Break due now" : "Waiting for your call to end" }
        guard Calendar.current.isDate(next, inSameDayAs: date), isWithinWorkingHours(next) else { return "No more breaks today" }
        return nil
    }

    /// The time left until the next break, for display in the menu.
    func countdownText(at date: Date) -> String {
        Self.format(nextNotificationDate(at: date).timeIntervalSince(date))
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

    private func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error {
                logProblem("Notification authorization error: \(error)")
            }
        }
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tick(at: Date())
            }
        }
    }

    /// Sends a reminder if one is due. Runs every 30 seconds.
    func tick(at now: Date) {
        guard isEnabled, isWithinWorkingHours(now) else {
            lastBusyObservedAt = nil
            return
        }

        guard now >= nextNotificationDate(at: now) else { return }

        guard !isCameraOrMicrophoneInUse() else {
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

    func sendBreakNotification() {
        notify(isSoundEnabled)
    }

    private static func sendNotification(hasSound: Bool) {
        let content = UNMutableNotificationContent()
        content.title = "Time for a break"
        content.body = "You've been at it a while — stand up, stretch, look away from the screen."
        content.sound = hasSound ? .default : nil

        // Always the same identifier, so each reminder replaces the last one in Notification Center.
        let request = UNNotificationRequest(identifier: "break-reminder", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                logProblem("Failed to schedule notification: \(error)")
            }
        }
    }
}
