import AppKit
import SwiftUI

/// A native secure field takes focus after mounting and handles Escape before the field editor clears it.
struct CloudKeyField: NSViewRepresentable {
    let prompt: String
    let label: String
    @Binding var text: String
    let isEnabled: Bool
    let submit: () -> Void
    let cancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(field: self) }

    func makeNSView(context: Context) -> SecureTextField {
        let field = SecureTextField()
        field.delegate = context.coordinator
        field.placeholderString = prompt
        field.setAccessibilityLabel(label)
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.font = .systemFont(ofSize: 13.5, weight: .medium)
        field.usesSingleLineMode = true
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: SecureTextField, context: Context) {
        context.coordinator.field = self
        field.isEnabled = isEnabled
        if field.stringValue != text { field.stringValue = text }
    }

    static func dismantleNSView(_ field: SecureTextField, coordinator: Coordinator) {
        field.delegate = nil
    }

    final class SecureTextField: NSSecureTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, self.window === window,
                      delegate != nil, isEnabled, !isHiddenOrHasHiddenAncestor else { return }
                window.makeFirstResponder(self)
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var field: CloudKeyField

        init(field: CloudKeyField) { self.field = field }

        func controlTextDidChange(_ notification: Notification) {
            guard let sender = notification.object as? NSSecureTextField else { return }
            field.text = sender.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            switch commandSelector {
            case #selector(NSResponder.cancelOperation(_:)):
                field.cancel()
            case #selector(NSResponder.insertNewline(_:)):
                field.submit()
            default:
                return false
            }
            return true
        }
    }
}

extension CloudKeyField {
    func styled() -> some View {
        self
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(AppPalette.hover, in: .rect(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(AppPalette.hairlineStrong))
    }
}
