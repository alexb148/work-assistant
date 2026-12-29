//
//  BreakReminderSection.swift
//  Work Assistant
//

import SwiftUI

/// The break reminder part of the menu bar panel.
struct BreakReminderSection: View {
    @ObservedObject var manager: BreakReminderManager

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Break reminders")
                .foregroundStyle(.secondary)

            HStack {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    nextBreak(at: context.date)
                }

                Spacer()

                Button("Reset") {
                    manager.resetTimer()
                }
            }

            Toggle("Enabled", isOn: $manager.isEnabled)
            Toggle("Sound", isOn: $manager.isSoundEnabled)

            // A Grid keeps the labels in one column and the pickers in another,
            // so all three controls line up and share the same width.
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                GridRow {
                    Text("Every")
                    Picker("Every", selection: $manager.intervalMinutes) {
                        Text("30 minutes").tag(30)
                        Text("45 minutes").tag(45)
                        Text("60 minutes").tag(60)
                        Text("90 minutes").tag(90)
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                    .gridColumnAlignment(.leading)
                }

                GridRow {
                    Text("Start")
                    timePicker("Start", selection: $manager.startMinutesOfDay)
                }

                GridRow {
                    Text("End")
                    timePicker("End", selection: $manager.endMinutesOfDay)
                }
            }

            HStack(spacing: 4) {
                ForEach(BreakReminderManager.orderedWeekdays, id: \.self) { weekday in
                    Toggle(
                        BreakReminderManager.weekdayInitial(weekday),
                        isOn: Binding(
                            get: { manager.enabledWeekdays.contains(weekday) },
                            set: { manager.toggleWeekday(weekday, isOn: $0) }
                        )
                    )
                    .toggleStyle(DayToggleStyle(fullName: BreakReminderManager.weekdayName(weekday)))
                }
            }

            Button("Send Test Notification") {
                manager.sendBreakNotification()
            }
            .controlSize(.small)
        }
    }

    /// The countdown, or why there isn't one. Both take the same height, so the panel doesn't jump.
    private func nextBreak(at date: Date) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let reason = manager.inactiveReason(at: date) {
                Text(reason)
            } else {
                Text("Next break")
                Text(manager.countdownText(at: date))
                    .font(.title2)
                    .monospacedDigit()
            }
        }
        .frame(height: 22)
        .accessibilityElement(children: .combine)
    }

    private func timePicker(_ title: String, selection: Binding<Int>) -> some View {
        Picker(title, selection: selection) {
            ForEach(Array(stride(from: 0, to: 24 * 60, by: 30)), id: \.self) { minutes in
                Text(timeLabel(minutesOfDay: minutes)).tag(minutes)
            }
        }
        .labelsHidden()
        .frame(maxWidth: .infinity)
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

/// A small square showing one letter, filled when on. Some days share a letter, so the full
/// name is given to VoiceOver and shown as a tooltip.
private struct DayToggleStyle: ToggleStyle {
    let fullName: String

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            configuration.label
                .foregroundStyle(configuration.isOn ? Color(nsColor: .alternateSelectedControlTextColor) : .primary)
                .frame(maxWidth: .infinity, minHeight: 24)
                .background(
                    configuration.isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary),
                    in: RoundedRectangle(cornerRadius: 5)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(fullName)
        .accessibilityRepresentation {
            Toggle(fullName, isOn: configuration.$isOn)
        }
    }
}
