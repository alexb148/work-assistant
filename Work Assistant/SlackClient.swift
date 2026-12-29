//
//  SlackClient.swift
//  Work Assistant
//

import Foundation

/// Everything the app tracks about the user's Slack state at one moment.
struct SlackStatus: Equatable {
    let isAway: Bool
    /// Slack's name for the emoji (e.g. ":calendar:"), or empty.
    let emoji: String
    let text: String

    /// True when no emoji or text is set. The user can still be active or away.
    var isBlank: Bool { emoji.isEmpty && text.isEmpty }
}

enum SlackError: Error {
    /// Slack answered but refused, e.g. a revoked token or a missing scope.
    case rejected(String)
    /// Offline, timed out, rate limited or Slack is having problems. Worth retrying.
    case unreachable
}

/// Reads the token owner's own status and presence. Never asks about anyone else.
struct SlackClient {
    private let session: URLSession

    init(session: URLSession = Self.makeSession()) {
        self.session = session
    }

    private static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.urlCache = nil
        config.httpShouldSetCookies = false
        return URLSession(configuration: config)
    }

    /// Slack errors that are temporary faults on its side rather than a problem with the token.
    private static let temporaryErrors: Set<String> = [
        "ratelimited", "internal_error", "fatal_error", "service_unavailable", "request_timeout", "team_added_to_org",
        "org_login_required",
    ]

    /// Throws a `SlackError` unless both requests succeed.
    func fetchStatus(token: String) async throws -> SlackStatus {
        async let profileResponse = call("users.profile.get", token: token)
        async let presenceResponse = call("users.getPresence", token: token)
        let (profileJSON, presenceJSON) = try await (profileResponse, presenceResponse)

        guard let profile = profileJSON["profile"] as? [String: Any],
              let presence = presenceJSON["presence"] as? String else { throw SlackError.unreachable }

        return SlackStatus(
            isAway: presence == "away",
            emoji: profile["status_emoji"] as? String ?? "",
            text: Self.unescape(profile["status_text"] as? String ?? "")
        )
    }

    private func call(_ method: String, token: String) async throws -> [String: Any] {
        var request = URLRequest(url: URL(string: "https://slack.com/api/\(method)")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SlackError.unreachable
        }
        guard json["ok"] as? Bool == true else {
            let error = json["error"] as? String ?? "unknown error"
            throw Self.temporaryErrors.contains(error) ? SlackError.unreachable : SlackError.rejected(error)
        }
        return json
    }

    /// Slack escapes these three characters in text. "&amp;" goes last so "&amp;lt;" isn't decoded twice.
    private static func unescape(_ text: String) -> String {
        text.replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}
