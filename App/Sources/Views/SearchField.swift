import AppKit
import SwiftUI

/// The search field above the list. ↑/↓ move through the results, Return opens the note at
/// its first match, Esc clears the search.
struct SearchField: NSViewRepresentable {
    let model: AppModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = "Search all notes  (⌘K)"
        field.delegate = context.coordinator
        field.sendsSearchStringImmediately = true
        field.sendsWholeSearchString = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 13)
        field.controlSize = .large
        (field.cell as? NSSearchFieldCell)?.cancelButtonCell?.target = context.coordinator
        (field.cell as? NSSearchFieldCell)?.cancelButtonCell?.action = #selector(Coordinator.clear(_:))
        model.searchField.field = field
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.model = model
        if field.stringValue != model.searchText { field.stringValue = model.searchText }
    }

    @MainActor
    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var model: AppModel
        init(model: AppModel) { self.model = model }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            model.setSearchText(field.stringValue)
        }

        @objc func clear(_ sender: Any?) {
            model.setSearchText("")
            model.searchField.field?.stringValue = ""
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveUp(_:)):
                model.moveSelection(by: -1)
            case #selector(NSResponder.moveDown(_:)):
                model.moveSelection(by: 1)
            case #selector(NSResponder.insertNewline(_:)):
                model.openSelectedInEditor()
            case #selector(NSResponder.cancelOperation(_:)):
                if model.searchText.isEmpty { model.editor.focus() } else { clear(nil) }
            default:
                return false
            }
            return true
        }
    }
}
