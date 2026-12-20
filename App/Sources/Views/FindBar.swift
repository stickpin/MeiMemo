import AppKit
import SwiftUI

/// Find and replace for the open note, between its title and its text. Both rows share one grid,
/// so the fields start and end at the same place; every control has the same height and corners.
struct FindBar: View {
    @Bindable var find: FindModel
    let editor: EditorBridge

    static let height: CGFloat = 28
    static let radius: CGFloat = 6
    private static let buttonsWidth: CGFloat = 190
    private static let gap: CGFloat = 6

    var body: some View {
        VStack(spacing: Self.gap) {
            HStack(spacing: Self.gap) {
                IconButton(symbol: find.showsReplace ? "chevron.down" : "chevron.right",
                           help: find.showsReplace ? "Hide replace" : "Show replace (⌥⌘F)") { find.showsReplace.toggle() }
                FieldBox {
                    BarField(text: $find.text, placeholder: "Find", editor: editor, isFind: true,
                             onReturn: { find.step($0 ? -1 : 1) }, onEscape: find.close)
                } trailing: {
                    Text(find.countText)
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(Color(find.ranges.isEmpty ? Theme.secondaryText : Theme.matchLabel))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 6)
                    OptionToggle(label: "Aa", help: "Match upper and lower case", isOn: $find.caseSensitive)
                    OptionToggle(label: "W", help: "Whole words only", isOn: $find.wholeWord)
                    OptionToggle(label: ".*", help: "Regular expression", isOn: $find.regex)
                }
                HStack(spacing: Self.gap) {
                    IconButton(symbol: "arrow.up", help: "Previous match (⇧⌘G)") { find.step(-1) }
                        .disabled(find.ranges.isEmpty)
                    IconButton(symbol: "arrow.down", help: "Next match (⌘G)") { find.step(1) }
                        .disabled(find.ranges.isEmpty)
                    Spacer(minLength: 0)
                    IconButton(symbol: "xmark", help: "Close (Esc)", action: find.close)
                }
                .frame(width: Self.buttonsWidth)
            }
            if find.showsReplace {
                HStack(spacing: Self.gap) {
                    Color.clear.frame(width: Self.height, height: Self.height)
                    FieldBox {
                        BarField(text: $find.replacement, placeholder: "Replace", editor: editor, isFind: false,
                                 onReturn: { _ in find.replaceCurrent() }, onEscape: find.close)
                    } trailing: {}
                    HStack(spacing: Self.gap) {
                        TextButton(title: "Replace", help: "Replace this match and go to the next (Return)",
                                   action: find.replaceCurrent)
                        TextButton(title: "All", help: "Replace every match in this note", action: find.replaceAll)
                    }
                    .disabled(!find.canReplace)
                    .frame(width: Self.buttonsWidth)
                }
            }
        }
        .padding(8)
        .background(Color(Theme.listBackground))
        .overlay(alignment: .bottom) { Rectangle().fill(Color(Theme.divider).opacity(0.6)).frame(height: 1) }
    }
}

/// The one field shape of the bar, with a blue edge while it has the keyboard.
private struct FieldBox<Field: View, Trailing: View>: View {
    @ViewBuilder let field: Field
    @ViewBuilder let trailing: Trailing
    @State private var isFocused = false

    var body: some View {
        HStack(spacing: 2) {
            field
                .environment(\.barFieldFocus, $isFocused)
                .padding(.leading, 9)
            trailing
        }
        .padding(.trailing, 3)
        .frame(height: FindBar.height)
        .background(RoundedRectangle(cornerRadius: FindBar.radius).fill(Color(Theme.fieldBackground)))
        .overlay {
            RoundedRectangle(cornerRadius: FindBar.radius)
                .strokeBorder(Color(isFocused ? Theme.accent : Theme.fieldBorder), lineWidth: isFocused ? 1.5 : 1)
        }
    }
}

private struct OptionToggle: View {
    let label: String
    let help: String
    @Binding var isOn: Bool

    var body: some View {
        Button { isOn.toggle() } label: {
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color(isOn ? Theme.primaryText : Theme.secondaryText))
                .frame(width: 26, height: 22)
                .background(RoundedRectangle(cornerRadius: FindBar.radius - 2).fill(isOn ? Color(Theme.selectedRow) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct IconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium))
        }
        .buttonStyle(BarButtonStyle(isFilled: false))
        .frame(width: FindBar.height)
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct TextButton: View {
    let title: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(title, action: action).buttonStyle(BarButtonStyle(isFilled: true)).help(help)
    }
}

private struct BarButtonStyle: ButtonStyle {
    let isFilled: Bool
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13))
            .foregroundStyle(Color(Theme.primaryText))
            .frame(maxWidth: .infinity)
            .frame(height: FindBar.height)
            .background {
                RoundedRectangle(cornerRadius: FindBar.radius)
                    .fill(Color(Theme.barButton).opacity(isFilled || (isHovered && isEnabled) ? 1 : 0))
                    .brightness(configuration.isPressed ? -0.08 : isFilled && isHovered && isEnabled ? 0.04 : 0)
            }
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.4)
            .onHover { isHovered = $0 }
    }
}

// MARK: Text field

private extension EnvironmentValues {
    @Entry var barFieldFocus: Binding<Bool> = .constant(false)
}

/// A bare text field that reports Return (with or without ⇧), Esc and its focus.
private struct BarField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let editor: EditorBridge
    let isFind: Bool
    let onReturn: (_ shift: Bool) -> Void
    let onEscape: () -> Void
    @Environment(\.barFieldFocus) private var focus

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = BarTextField()
        field.editor = editor
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.cell?.isScrollable = true
        field.font = NSFont(name: EditorFont.defaultName, size: 13) ?? .monospacedSystemFont(ofSize: 13, weight: .regular)
        field.textColor = Theme.editorText
        field.placeholderString = placeholder
        field.setAccessibilityLabel(placeholder)
        field.delegate = context.coordinator
        field.stringValue = text
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.onFocus = { [weak coordinator = context.coordinator] in coordinator?.parent.focus.wrappedValue = true }
        if isFind { editor.findField = field } else { editor.replaceField = field }
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: BarField
        init(_ parent: BarField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.editor.undoReachesNote = false
            parent.text = field.stringValue
        }

        func controlTextDidEndEditing(_ notification: Notification) { parent.focus.wrappedValue = false }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)):
                let event = NSApp.currentEvent
                parent.onReturn(event?.type == .keyDown && event?.modifierFlags.contains(.shift) == true)
            case #selector(NSResponder.cancelOperation(_:)):
                parent.onEscape()
            case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)):
                let editor = parent.editor
                guard let other = parent.isFind ? editor.replaceField : editor.findField, other.window != nil else { return true }
                other.window?.makeFirstResponder(other)
            default:
                return false
            }
            return true
        }
    }
}

private final class BarTextField: NSTextField {
    weak var editor: EditorBridge?
    var onFocus: (() -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil, let editor, editor.findField === self, editor.focusesNewFindField { editor.focusFindField() }
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok {
            (currentEditor() as? NSTextView)?.insertionPointColor = Theme.caret
            DispatchQueue.main.async { [weak self] in self?.onFocus?() }
        }
        return ok
    }

    /// The field's own undo, or the note's right after a replacement.
    @objc(undoManagerForTextView:) func undoManager(for view: NSTextView) -> UndoManager? {
        if let editor, editor.undoReachesNote { return editor.textView?.undoManager }
        return ownUndo
    }
    private let ownUndo = UndoManager()
}
