//
//  AppHeader.swift
//  Work Assistant
//

import SwiftUI

/// The app's name, version and build time, at the top of the panel.
struct AppHeader: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Work Assistant")
                .font(.title3.bold())
            Text(Self.details)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private static let details = details(version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String, built: buildDate)

    /// e.g. "Version 1.0.0 · Built 29 Dec 2026, 11:50"
    static func details(version: String?, built: Date?) -> String {
        [version.map { "Version \($0)" }, built.map { "Built \(dateFormatter.string(from: $0))" }]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    /// When the app file was made. Copying or installing the app keeps this date.
    private static var buildDate: Date? {
        try? Bundle.main.executableURL?.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")   // stays 24-hour whatever the Mac's setting
        formatter.dateFormat = "d MMM yyyy, HH:mm"
        return formatter
    }()
}
