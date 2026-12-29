//
//  PanelStyle.swift
//  Work Assistant
//

import SwiftUI

/// A bold title and the rows below it.
struct PanelSection<Title: View, Rows: View>: View {
    @ViewBuilder let title: Title
    @ViewBuilder let rows: Rows

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            title.font(.headline)
            rows
        }
    }
}

/// A label on the left and its control on the right. The label is hidden from VoiceOver,
/// so the control needs a full name of its own.
struct PanelRow<Control: View>: View {
    let title: String
    @ViewBuilder let control: Control

    var body: some View {
        HStack {
            Text(title)
                .accessibilityHidden(true)
            Spacer(minLength: 8)
            control
        }
        .frame(minHeight: 24)
    }
}

/// A switch on the right of its label.
struct PanelSwitch: View {
    let title: String
    var font: Font = .body
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(title)
                .font(font)
                .frame(maxWidth: .infinity, alignment: .leading)
                // Unlike a checkbox, a switch ignores clicks on its label.
                .contentShape(Rectangle())
                .onTapGesture { isOn.toggle() }
        }
        .toggleStyle(.switch)
        .controlSize(.mini)
        .frame(minHeight: 24)
    }
}

/// A whole row that acts as a button, highlighted under the pointer like a menu item.
struct PanelRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration)
    }

    private struct Row: View {
        let configuration: Configuration
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .frame(minHeight: 24)
                .contentShape(Rectangle())
                .background {
                    // Wider than the row, so the text keeps its place in the column.
                    RoundedRectangle(cornerRadius: 5)
                        .fill(.primary.opacity(configuration.isPressed ? 0.2 : isHovered ? 0.1 : 0))
                        .padding(.horizontal, -6)
                }
                .onHover { isHovered = $0 }
        }
    }
}
