import Foundation
import Testing

struct SlackStatusManagerTests {
    private final class Notifications {
        var sent: [String] = []
        var removed = 0
    }

    private let temporary = TemporaryLog()
    private let notifications = Notifications()

    private func makeManager() -> SlackStatusManager {
        SlackStatusManager(log: temporary.open(), refusedNotification: RefusedNotification(
            send: { [notifications] in notifications.sent.append($0) },
            remove: { [notifications] in notifications.removed += 1 }
        ))
    }

    @Test func outageKeepsTheStatusAndLogsNothing() {
        let manager = makeManager()
        manager.handle(.success(.lunch))
        manager.handle(.failure(SlackError.unreachable))
        #expect(manager.current == .lunch)
        #expect(manager.problem == "Can't reach Slack. Will keep trying.")
        #expect(manager.log.entries.count == 1)

        manager.handle(.success(.lunch))
        #expect(manager.problem == nil)
        #expect(manager.log.entries.count == 1)
        #expect(notifications.sent.isEmpty)
    }

    @Test func eachRunOfRefusalsNotifiesOnce() {
        let manager = makeManager()
        manager.handle(.success(.lunch))
        manager.handle(.failure(SlackError.rejected("token_revoked")))
        manager.handle(.failure(SlackError.unreachable))
        manager.handle(.failure(SlackError.rejected("token_revoked")))
        #expect(manager.current == nil)
        #expect(manager.isRefused)
        #expect(notifications.sent == ["token_revoked"])

        manager.handle(.success(.lunch))
        #expect(!manager.isRefused)
        #expect(notifications.removed == 1)

        manager.handle(.failure(SlackError.rejected("invalid_auth")))
        #expect(notifications.sent == ["token_revoked", "invalid_auth"])
        #expect(manager.log.entries.count == 1)
    }

    @Test func failedLogWriteIsShownThenRecovers() {
        let manager = makeManager()
        manager.handle(.success(.active))
        temporary.setFolderWritable(false)
        manager.handle(.success(.lunch))
        #expect(manager.problem?.hasPrefix("Couldn't update the log") == true)

        temporary.setFolderWritable(true)
        manager.handle(.success(.lunch))
        #expect(manager.problem == nil)
        #expect(manager.log.entries.map(\.status) == [.active, .lunch])
    }
}
