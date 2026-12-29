//
//  SlackStatusManager.swift
//  Work Assistant
//

import AppKit
import Combine

/// Checks Slack once a minute, all day, whenever a token is set and the Mac is awake, and logs each change.
@MainActor
final class SlackStatusManager: ObservableObject {

    /// The status from the last successful check. Kept while Slack can't be reached.
    @Published private(set) var current: SlackStatus?
    /// What's currently wrong, in words for the panel. Nil when the last check worked.
    @Published private(set) var problem: String?
    @Published private(set) var hasToken = false

    let log = StatusLog()

    private static let pollInterval: TimeInterval = 60
    /// About two missed checks. A change found after longer than this has only an approximate time.
    private static let gapThreshold: TimeInterval = 150
    private static let lastCheckedKey = "slackLastCheckedAt"

    private let client = SlackClient()
    /// When Slack was last checked and any change safely logged. Saved, so gaps are spotted after a quit or crash.
    private(set) var lastChecked = UserDefaults.standard.object(forKey: lastCheckedKey) as? Date {
        didSet { UserDefaults.standard.set(lastChecked, forKey: Self.lastCheckedKey) }
    }
    private var token: String? {
        didSet { hasToken = token != nil }
    }
    private var timer: Timer?
    private var checkTask: Task<Void, Never>?
    private var activity: NSObjectProtocol?
    private var observers: Set<AnyCancellable> = []

    /// Called once at app launch, so tracking doesn't wait for the panel to be opened.
    func start() {
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.publisher(for: NSWorkspace.willSleepNotification)
            .sink { [weak self] _ in self?.stopPolling() }
            .store(in: &observers)
        workspace.publisher(for: NSWorkspace.didWakeNotification)
            .sink { [weak self] _ in self?.startPolling() }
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
            do { try TokenStore.save(value) } catch { print("Failed to save SLACK_TOKEN: \(error)") }
        }
        #endif

        startPolling()
    }

    func setToken(_ value: String) throws {
        try TokenStore.save(value)
        token = value
        current = nil   // the new token may belong to a different account
        problem = nil
        startPolling()
    }

    // MARK: - Checking

    private func startPolling() {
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
        check()
    }

    private func loadToken() {
        do {
            token = try TokenStore.read()
            problem = nil
        } catch {
            print("Failed to read the Slack token: \(error)")
            problem = "Couldn't read the Slack token from the Keychain: \(error.localizedDescription)"
        }
    }

    private func stopPolling() {
        timer?.invalidate()
        timer = nil
        checkTask?.cancel()
        checkTask = nil
    }

    private func check() {
        guard let token, checkTask == nil else { return }
        checkTask = Task { [weak self, client] in
            let result: Result<SlackStatus, Error>
            do {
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

    private func handle(_ result: Result<SlackStatus, Error>) {
        switch result {
        case .success(let status):
            current = status
            record(status)
        case .failure(SlackError.rejected(let reason)):
            current = nil   // it can't be refreshed, so don't show it as if it were up to date
            problem = "Slack refused the request: \(reason)"
        case .failure:
            problem = "Can't reach Slack. Will keep trying."
        }
    }

    private func record(_ status: SlackStatus) {
        let now = Date()
        let gapStart = lastChecked.flatMap { now.timeIntervalSince($0) > Self.gapThreshold ? $0 : nil }
        do {
            try log.record(status, at: now, lastChecked: gapStart)
            lastChecked = now
            problem = nil
        } catch {
            print("Failed to update the Slack status log: \(error)")
            problem = "Couldn't update the log: \(error.localizedDescription)"
        }
    }

    private func purgeLog() {
        do {
            try log.purge()
        } catch {
            print("Failed to purge the Slack status log: \(error)")
        }
    }
}
