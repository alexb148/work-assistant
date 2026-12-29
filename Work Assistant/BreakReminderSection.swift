//
//  BreakReminderSection.swift
//  Work Assistant
//

import SwiftUI

/// The break reminder part of the menu bar panel.
struct BreakReminderSection: View {
    @ObservedObject var manager: BreakReminderManager

    /// The same for all three pickers, so they line up on both sides.
    private static let pickerWidth: CGFloat = 150

    @State private var isPanelVisible = false

    var body: some View {
        PanelSection {
            PanelSwitch(title: "Break reminders", font: .headline, isOn: $manager.isEnabled)
        } rows: {
            HStack {
                // Not a Group, which would give each branch its own WindowVisibility.
                ZStack(alignment: .leading) {
                    // The panel's views stay alive after it closes, so without this it would redraw all day.
                    if isPanelVisible {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            countdown(at: context.date)
                        }
                    } else {
                        countdown(at: .now)
                    }
                }
                .background(WindowVisibility(isVisible: $isPanelVisible))

                Spacer(minLength: 8)

                Button("Reset") {
                    manager.resetTimer()
                }
            }
            .padding(.bottom, 4)

            PanelRow(title: "Every") {
                Picker("Every", selection: $manager.intervalMinutes) {
                    Text("30 minutes").tag(30)
                    Text("45 minutes").tag(45)
                    Text("60 minutes").tag(60)
                    Text("90 minutes").tag(90)
                }
                .labelsHidden()
                .frame(width: Self.pickerWidth)
            }

            PanelRow(title: "From") {
                timePicker("From", selection: $manager.startMinutesOfDay)
            }

            PanelRow(title: "Until") {
                timePicker("Until", selection: $manager.endMinutesOfDay)
            }

            HStack(spacing: 0) {
                let weekdays = BreakReminderManager.orderedWeekdays
                ForEach(weekdays, id: \.self) { weekday in
                    Toggle(
                        BreakReminderManager.weekdayInitial(weekday),
                        isOn: Binding(
                            get: { manager.enabledWeekdays.contains(weekday) },
                            set: { manager.toggleWeekday(weekday, isOn: $0) }
                        )
                    )
                    .toggleStyle(DayToggleStyle(fullName: BreakReminderManager.weekdayName(weekday)))

                    if weekday != weekdays.last { Spacer(minLength: 0) }
                }
            }
            .padding(.vertical, 2)

            PanelSwitch(title: "Sound", isOn: $manager.isSoundEnabled)
        }
    }

    /// The time left, or a message if there isn't any. Both take the same height, so the panel doesn't jump.
    private func countdown(at date: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let message = manager.countdownMessage(at: date) {
                Text(message)
                    .font(.title3)
            } else {
                Text(manager.countdownText(at: date))
                    .font(.system(size: 30, weight: .medium, design: .rounded))
                    .monospacedDigit()
                Text("until your next break")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(height: 50)
        .accessibilityElement(children: .combine)
    }

    private func timePicker(_ title: String, selection: Binding<Int>) -> some View {
        Picker(title, selection: selection) {
            ForEach(Array(stride(from: 0, to: 24 * 60, by: 30)), id: \.self) { minutes in
                Text(timeLabel(minutesOfDay: minutes)).tag(minutes)
            }
        }
        .labelsHidden()
        .frame(width: Self.pickerWidth)
    }

    private func timeLabel(minutesOfDay: Int) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        var components = DateComponents()
        components.hour = minutesOfDay / 60
        components.minute = minutesOfDay % 60
        let date = Calendar.current.date(from: components) ?? Date()
        return formatter.string(from: date)
    }
}

/// A small circle showing one letter, filled when on. Some days share a letter, so the full
/// name is given to VoiceOver and shown as a tooltip.
private struct DayToggleStyle: ToggleStyle {
    let fullName: String

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            configuration.label
                .font(.callout.weight(.medium))
                .foregroundStyle(configuration.isOn ? Color(nsColor: .alternateSelectedControlTextColor) : .primary)
                .frame(width: 26, height: 26)
                .background(
                    configuration.isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.1)),
                    in: Circle()
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(fullName)
        .accessibilityRepresentation {
            Toggle(fullName, isOn: configuration.$isOn)
        }
    }
}
