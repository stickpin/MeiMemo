import AppKit
import SwiftUI

/// A password field (NSSecureTextField) whose binding is updated on every keystroke, on paste
/// and AutoFill, and when editing ends. SwiftUI's SecureField inside a grouped Form did not
/// always pass the typed text on, which left "Set Password" disabled.
struct PasswordField: NSViewRepresentable {
    let placeholder: String
    @Binding var text: String
    var onSubmit: (() -> Void)?
    var focusOnAppear = false

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSSecureTextField {
        let field = NSSecureTextField()
        field.placeholderString = placeholder
        field.delegate = context.coordinator
        field.bezelStyle = .roundedBezel
        field.target = context.coordinator
        field.action = #selector(Coordinator.changed(_:))
        if focusOnAppear {
            DispatchQueue.main.async { field.window?.makeFirstResponder(field) }
        }
        return field
    }

    func updateNSView(_ field: NSSecureTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: PasswordField
        init(_ parent: PasswordField) { self.parent = parent }

        @objc func changed(_ sender: NSSecureTextField) { push(sender) }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSSecureTextField { push(field) }
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            if let field = notification.object as? NSSecureTextField { push(field) }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.insertNewline(_:)), let onSubmit = parent.onSubmit else { return false }
            if let field = control as? NSSecureTextField { push(field) }
            onSubmit()
            return true
        }

        private func push(_ field: NSSecureTextField) {
            if parent.text != field.stringValue { parent.text = field.stringValue }
        }
    }
}

/// Ends editing in the key window, so every field has passed its text on, then runs `action`.
@MainActor
func commitFieldsThen(_ action: @escaping @MainActor () -> Void) {
    NSApp.keyWindow?.makeFirstResponder(nil)
    DispatchQueue.main.async { action() }
}
