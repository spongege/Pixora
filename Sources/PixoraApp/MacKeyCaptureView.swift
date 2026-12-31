#if os(macOS)
import SwiftUI
import AppKit
import PixoraInput

/// Zero-latency NSView key event capture for macOS gameplay without triggering system alert beeps.
struct MacKeyCaptureView: NSViewRepresentable {
    let mapping: KeyboardMapping
    let onAction: (KeyboardAction, Bool) -> Void

    func makeNSView(context: Context) -> KeyCaptureNSView {
        let view = KeyCaptureNSView()
        view.mapping = mapping
        view.onAction = onAction
        DispatchQueue.main.async {
            view.window?.makeFirstResponder(view)
        }
        return view
    }

    func updateNSView(_ nsView: KeyCaptureNSView, context: Context) {
        nsView.mapping = mapping
        nsView.onAction = onAction
        if nsView.window?.firstResponder !== nsView {
            DispatchQueue.main.async {
                nsView.window?.makeFirstResponder(nsView)
            }
        }
    }
}

final class KeyCaptureNSView: NSView {
    var mapping = KeyboardMapping()
    var onAction: ((KeyboardAction, Bool) -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        super.mouseDown(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if event.isARepeat { return }
        if event.modifierFlags.contains(.command) {
            super.keyDown(with: event)
            return
        }
        if let action = mapping.action(forKeyCode: event.keyCode) {
            onAction?(action, true)
        }
    }

    override func keyUp(with event: NSEvent) {
        if let action = mapping.action(forKeyCode: event.keyCode) {
            onAction?(action, false)
        }
    }
}
#endif
