//
//  SlackStatusManager.swift
//  Work Assistant
//

import AppKit
import Combine
import UserNotifications

/// Checks Slack once a minute, all day, whenever a token is set and the Mac is awake, and logs each change.
@MainActor
final class SlackStatusManager: ObservableObject {

    /// The status from the last successful check. Kept while Slack can't be reached.
    @Published private(set) var current: SlackStatus?
    /// What's currently wrong, in words for the panel. Nil when the last check worked.
    @Published private(set) var problem: String?
    @Published private(set) var hasToken = false

    let log: StatusLog

    private static let pollInterval: TimeInterval = 60
    /// Gives the network time to reconnect after waking.
    private static let wakeDelay: Duration = .seconds(5)

    private let client = SlackClient()
    private let refusedNotification: RefusedNotification
    private var token: String? {
        didSet { hasToken = token != nil }
    }
    /// True from Slack's first refusal until a check works again, so only the first one notifies.
    @Published private(set) var isRefused = false {
        didSet {
            guard oldValue, !isRefused else { return }
            refusedNotification.remove()
        }
    }
    private var timer: Timer?
    private var checkTask: Task<Void, Never>?
    private var activity: NSObjectProtocol?
    private var observers: Set<AnyCancellable> = []

    /// Tests pass their own log and notification. The app uses the real ones.
    init(log: StatusLog? = nil, refusedNotification: RefusedNotification? = nil) {
        self.log = log ?? StatusLog()
        self.refusedNotification = refusedNotification ?? .live
    }

    /// Called once at app launch, so tracking doesn't wait for the panel to be opened.
    func start() {
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.publisher(for: NSWorkspace.willSleepNotification)
            .sink { [weak self] _ in self?.stopPolling() }
            .store(in: &observers)
        workspace.publisher(for: NSWorkspace.didWakeNotification)
            .sink { [weak self] _ in self?.startPolling(after: Self.wakeDelay) }
            .store(in: &observers)
        // Also arrives after waking if the date changed during sleep.
        NotificationCenter.default.publisher(for: .NSCalendarDayChanged)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.purgeLog() }
            .store(in: &observers)
        purgeLog()

        #if DEBUG
        // Lets a development build be given a token from the command line, without the prompt.
        if let value = ProcessInfo.processInfo.environment["SLACK_TOKEN"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           value.hasPrefix(TokenStore.prefix) {
            do { try TokenStore.save(value) } catch { logProblem("Failed to save SLACK_TOKEN: \(error)") }
        }
        #endif

        startPolling()
    }

    func setToken(_ value: String) throws {
        try TokenStore.save(value)
        token = value
        current = nil   // the new token may belong to a different account
        problem = nil
        isRefused = false
        startPolling()
    }

    // MARK: - Checking

    private func startPolling(after delay: Duration = .zero) {
        stopPolling()
        if token == nil { loadToken() }
        guard token != nil else { return }

        // Stops App Nap from delaying the timer. The Mac can still sleep as normal.
        if activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep,
                reason: "Checking Slack status once a minute"
            )
        }

        let newTimer = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.check()
            }
        }
        newTimer.tolerance = Self.pollInterval / 4   // lets macOS batch wake-ups to save power
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
        check(after: delay)
    }

    private func loadToken() {
        do {
            token = try TokenStore.read()
            problem = nil
        } catch {
            logProblem("Failed to read the Slack token: \(error)")
            problem = "Couldn't read the Slack token from the Keychain: \(error.localizedDescription)"
        }
    }

    private func stopPolling() {
        timer?.invalidate()
        timer = nil
        checkTask?.cancel()
        checkTask = nil
    }

    /// Does nothing if there's no token or a check is already running.
    func check(after delay: Duration = .zero) {
        guard let token, checkTask == nil else { return }
        checkTask = Task { [weak self, client] in
            let result: Result<SlackStatus, Error>
            do {
                try await Task.sleep(for: delay)
                result = .success(try await client.fetchStatus(token: token))
            } catch {
                result = .failure(error)
            }
            // Cancelled means the Mac is going to sleep or the token changed, so the answer is stale.
            guard let self, !Task.isCancelled else { return }
            self.checkTask = nil
            self.handle(result)
        }
    }

    func handle(_ result: Result<SlackStatus, Error>) {
        switch result {
        case .success(let status):
            current = status
            isRefused = false
            record(status)
        case .failure(SlackError.rejected(let reason)):
            current = nil   // it can't be refreshed, so don't show it as if it were up to date
            problem = "Slack refused the request: \(reason)"
            if !isRefused { refusedNotification.send(reason) }
            isRefused = true
        case .failure:
            problem = "Can't reach Slack. Will keep trying."
        }
    }

    private func record(_ status: SlackStatus) {
        do {
            try log.record(status, at: Date())
            problem = nil
        } catch {
            logProblem("Failed to update the Slack status log: \(error)")
            problem = "Couldn't update the log: \(error.localizedDescription)"
        }
    }

    private func purgeLog() {
        do {
            try log.purge()
        } catch {
            logProblem("Failed to purge the Slack status log: \(error)")
        }
    }
}

/// Tells the user when Slack starts refusing requests. Without it, logging could stop for days
/// before anyone opened the panel. Replaceable, so tests don't send real notifications.
struct RefusedNotification {
    var send: (_ reason: String) -> Void
    var remove: () -> Void

    private static let identifier = "slack-refused"

    static let live = RefusedNotification(
        send: { reason in
            let content = UNMutableNotificationContent()
            content.title = "Slack status logging has stopped"
            content.body = "Slack refused the request (\(reason)). You may need to set a new token from the Work Assistant menu."

            let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
            UNUserNotificationCenter.current().add(request) { error in
                if let error {
                    logProblem("Failed to schedule notification: \(error)")
                }
            }
        },
        remove: {
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [identifier])
        }
    )
}
