//
//  SlackLogMenu.swift
//  Work Assistant
//

import AppKit

/// The "Slack Status Logs" menu. AppKit rather than SwiftUI, because SwiftUI menu items
/// can't align text to the right.
final class SlackLogMenu: NSObject {
    private static let maxEntries = 30
    /// Where the times end, measured from the start of the text.
    private static let rowWidth: CGFloat = 280

    private let manager: SlackStatusManager

    init(manager: SlackStatusManager) {
        self.manager = manager
    }

    /// Opens beside the panel at the height of the click, like a submenu.
    func open() {
        let menu = makeMenu()
        var point = NSEvent.mouseLocation
        if let panel = NSApp.currentEvent?.window ?? NSApp.keyWindow {
            point.x = Self.menuX(width: menu.size.width, panel: panel.frame, screen: panel.screen?.visibleFrame)
            // Opened from the keyboard or VoiceOver, the pointer could be anywhere.
            if !panel.frame.contains(NSEvent.mouseLocation) { point.y = panel.frame.midY }
        }
        point.y += 12
        menu.popUp(positioning: nil, at: point, in: nil)
    }

    /// To the right of the panel, or to the left if it wouldn't fit on the screen.
    static func menuX(width: CGFloat, panel: NSRect, screen: NSRect?) -> CGFloat {
        let overlap: CGFloat = 8
        let right = panel.maxX - overlap
        guard let screen, right + width > screen.maxX else { return right }
        return max(screen.minX, panel.minX - width + overlap)
    }

    /// Built each time it opens, so it's always up to date and costs nothing when closed.
    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        addEntries(to: menu)
        menu.addItem(.separator())

        if let lastChecked = manager.log.lastChecked {
            let day = Calendar.current.isDateInToday(lastChecked) ? "" : Self.dayLabel(lastChecked).replacingOccurrences(of: "Yesterday", with: "yesterday") + " "
            let item = NSMenuItem(title: "Last checked \(day)\(Self.timeFormatter.string(from: lastChecked))", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        addAction("Check Now", #selector(checkNow), isEnabled: manager.hasToken, to: menu)
        addAction("Show Log in Finder", #selector(showLog), isEnabled: FileManager.default.fileExists(atPath: manager.log.file.path), to: menu)
        addAction("Set Slack Token…", #selector(setToken), to: menu)
        return menu
    }

    // MARK: - Entries

    private func addEntries(to menu: NSMenu) {
        let entries = manager.log.entries
        guard !entries.isEmpty else {
            let item = NSMenuItem(title: "Nothing recorded yet", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
            return
        }

        var currentDay: String?
        for index in entries.indices.suffix(Self.maxEntries).reversed() {
            let entry = entries[index]
            let day = Self.dayLabel(entry.date)
            if day != currentDay {
                menu.addItem(.sectionHeader(title: day))
                currentDay = day
            }
            let wasCleared = entry.status.isBlank && index > 0 && !entries[index - 1].status.isBlank
            menu.addItem(Self.row(for: entry, wasCleared: wasCleared))
        }
    }

    private static func row(for entry: LogEntry, wasCleared: Bool) -> NSMenuItem {
        let name = wasCleared ? "Status cleared" : entry.status.name
        let suffix = entry.status.isBlank && !wasCleared ? "" : entry.status.awaySuffix
        // "~" means the change was found after a gap, so the time is approximate.
        let time = (entry.lastChecked == nil ? "" : "~") + timeFormatter.string(from: entry.date)

        let paragraph = NSMutableParagraphStyle()
        paragraph.tabStops = [NSTextTab(textAlignment: .right, location: rowWidth)]
        let size = NSFont.menuFont(ofSize: 0).pointSize
        var attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular),
            .paragraphStyle: paragraph,
        ]
        if wasCleared { attributes[.foregroundColor] = NSColor.secondaryLabelColor }

        let nameWidth = rowWidth - ((suffix + time) as NSString).size(withAttributes: attributes).width - 16
        let shortName = truncate(name, to: nameWidth, attributes: attributes)
        let item = NSMenuItem(title: name + suffix, action: nil, keyEquivalent: "")
        if shortName != name { item.toolTip = name + suffix }
        item.attributedTitle = NSAttributedString(
            string: shortName + suffix + "\t" + time,
            attributes: attributes
        )
        return item
    }

    private static func truncate(_ text: String, to width: CGFloat, attributes: [NSAttributedString.Key: Any]) -> String {
        func fits(_ text: String) -> Bool { (text as NSString).size(withAttributes: attributes).width <= width }
        guard !fits(text) else { return text }
        var shortened = text
        while !shortened.isEmpty, !fits(shortened + "…") { shortened.removeLast() }
        return shortened + "…"
    }

    private static func dayLabel(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        return dayFormatter.string(from: date)
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE d MMM"
        return formatter
    }()

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")   // stays 24-hour whatever the Mac's setting
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    // MARK: - Actions

    private func addAction(_ title: String, _ action: Selector, isEnabled: Bool = true, to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.isEnabled = isEnabled
        menu.addItem(item)
    }

    @objc private func checkNow() { manager.check() }
    @objc private func showLog() { NSWorkspace.shared.activateFileViewerSelecting([manager.log.file]) }
    @objc private func setToken() { SlackTokenPrompt.run(manager: manager) }
}
