//
//  WindowVisibility.swift
//  Work Assistant
//

import SwiftUI

/// An invisible view that reports whether the window it's in can be seen.
struct WindowVisibility: NSViewRepresentable {
    @Binding var isVisible: Bool

    func makeNSView(context: Context) -> ReporterView { ReporterView() }

    func updateNSView(_ view: ReporterView, context: Context) {
        view.onChange = { if isVisible != $0 { isVisible = $0 } }
    }

    final class ReporterView: NSView {
        var onChange: ((Bool) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard let window else { return }
            NotificationCenter.default.addObserver(
                self, selector: #selector(report), name: NSWindow.didChangeOcclusionStateNotification, object: window
            )
            // Not straight away, as SwiftUI is still building the view.
            DispatchQueue.main.async { [weak self] in self?.report() }
        }

        @objc private func report() {
            onChange?(window?.occlusionState.contains(.visible) == true)
        }
    }
}
