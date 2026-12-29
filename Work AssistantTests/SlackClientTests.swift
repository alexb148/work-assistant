import Foundation
import Testing

/// Answers requests from a table instead of the network.
private final class StubProtocol: URLProtocol {
    /// Keyed by token, so tests running at the same time don't share answers.
    nonisolated(unsafe) static var responses: [String: [String: (Int, String)]] = [:]
    static let lock = NSLock()

    nonisolated override class func canInit(with request: URLRequest) -> Bool { true }
    nonisolated override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    nonisolated override func stopLoading() {}

    nonisolated override func startLoading() {
        let token = request.value(forHTTPHeaderField: "Authorization")?.replacingOccurrences(of: "Bearer ", with: "") ?? ""
        let answer = Self.lock.withLock { Self.responses[token]?[request.url!.lastPathComponent] }
        guard let (code, body) = answer else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

struct SlackClientTests {
    private let away = #"{"ok":true,"presence":"away"}"#

    private func fetch(profile: String?, presence: String?, code: Int = 200) async -> Result<SlackStatus, Error> {
        let token = UUID().uuidString
        StubProtocol.lock.withLock {
            StubProtocol.responses[token] = [
                "users.profile.get": profile.map { (code, $0) },
                "users.getPresence": presence.map { (code, $0) },
            ].compactMapValues { $0 }
        }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        do {
            return .success(try await SlackClient(session: URLSession(configuration: config)).fetchStatus(token: token))
        } catch {
            return .failure(error)
        }
    }

    private func isUnreachable(_ result: Result<SlackStatus, Error>) -> Bool {
        if case .failure(SlackError.unreachable) = result { true } else { false }
    }

    @Test func readsStatusAndPresence() async throws {
        let result = await fetch(
            profile: #"{"ok":true,"profile":{"status_emoji":":calendar:","status_text":"A &amp; B &lt;3 &amp;lt;"}}"#, presence: away
        )
        #expect(try result.get() == SlackStatus(isAway: true, emoji: ":calendar:", text: "A & B <3 &lt;"))
    }

    @Test func missingStatusMeansBlank() async throws {
        let result = await fetch(profile: #"{"ok":true,"profile":{}}"#, presence: #"{"ok":true,"presence":"active"}"#)
        #expect(try result.get() == .active)
    }

    @Test func needsBothRequestsToSucceed() async {
        #expect(isUnreachable(await fetch(profile: #"{"ok":true,"profile":{}}"#, presence: nil)))
        #expect(isUnreachable(await fetch(profile: nil, presence: away)))
    }

    @Test func serverErrorsAndOddPagesAreRetried() async {
        #expect(isUnreachable(await fetch(profile: "{}", presence: away, code: 503)))
        #expect(isUnreachable(await fetch(profile: "<html>Hotel Wi-Fi</html>", presence: away)))
    }

    @Test(arguments: ["ratelimited", "internal_error", "org_login_required"])
    func temporarySlackErrorsAreRetried(_ error: String) async {
        #expect(isUnreachable(await fetch(profile: #"{"ok":false,"error":"\#(error)"}"#, presence: away)))
    }

    @Test(arguments: ["invalid_auth", "token_revoked", "missing_scope"])
    func tokenProblemsAreRefusals(_ error: String) async {
        let result = await fetch(profile: #"{"ok":false,"error":"\#(error)"}"#, presence: away)
        guard case .failure(SlackError.rejected(let reason)) = result else {
            Issue.record("Expected a refusal, got \(result)")
            return
        }
        #expect(reason == error)
    }
}
