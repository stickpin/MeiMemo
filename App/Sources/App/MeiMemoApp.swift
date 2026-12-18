import AppKit
import SwiftUI

@main
struct MeiMemoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model: AppModel
    @AppStorage(SettingsKey.fontSize) private var fontSize = EditorFont.defaultSize

    init() {
        #if DEBUG
        SelfTest.runIfRequested()
        #endif
        _model = State(initialValue: AppModel())
    }

    var body: some Scene {
        Window("MeiMemo", id: "main") {
            MainView(model: model)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 760)
        .commands { commands }

        Settings {
            SettingsView(model: model)
        }
    }

    @CommandsBuilder private var commands: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About MeiMemo") { AboutPanel.show() }
        }
        CommandGroup(after: .appSettings) {
            Button("Lock MeiMemo") { model.lockNow() }
                .keyboardShortcut("l", modifiers: [.command, .control])
                .disabled(!model.lock.hasPassword || model.isLocked)
        }
        CommandGroup(replacing: .newItem) {
            Button("New Note") { model.newNote() }
                .keyboardShortcut("n")
        }
        CommandGroup(after: .newItem) {
            Divider()
            Button("Import Text Files…") { Importer.run(into: model) }
                .keyboardShortcut("i", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .printItem) {}
        CommandGroup(replacing: .textEditing) {
            Button("Find…") {
                // ⌘F searches inside the note while typing in it, otherwise all notes.
                if model.editor.isFocused { model.editor.findBar(.showFindPanel) } else { model.searchField.focus() }
            }
            .keyboardShortcut("f")
            Button("Find Next") {
                if model.editor.isFocused && model.query == nil { model.editor.findBar(.next) } else { model.showMatch(offset: 1) }
            }
            .keyboardShortcut("g")
            Button("Find Previous") {
                if model.editor.isFocused && model.query == nil { model.editor.findBar(.previous) } else { model.showMatch(offset: -1) }
            }
            .keyboardShortcut("g", modifiers: [.command, .shift])
            Button("Use Selection for Find") { model.editor.findBar(.setFindString) }
                .keyboardShortcut("e")
            Divider()
            Button("Search All Notes") { model.searchField.focus() }
                .keyboardShortcut("k")
        }
        CommandMenu("Note") {
            Button(model.current?.isPinned == true ? "Unpin" : "Pin") { model.togglePin() }
                .keyboardShortcut("p")
                .disabled(model.current == nil)
            Button(model.current?.isArchived == true ? "Move Out of Archive" : "Archive") { model.toggleArchive() }
                .keyboardShortcut("a", modifiers: [.command, .control])
                .disabled(model.current == nil)
            Menu("Tag") {
                ForEach(model.tags) { tag in
                    Button(tag.name) { model.setTag(tag) }
                }
                Divider()
                Button("No Tag") { model.setTag(nil) }
            }
            .disabled(model.current == nil)
            Button("Delete…") {
                // While typing in the editor, ⌘⌫ keeps its text meaning (delete to the start of the line).
                if model.editor.isFocused {
                    model.editor.textView?.doCommand(by: #selector(NSResponder.deleteToBeginningOfLine(_:)))
                } else {
                    model.delete()
                }
            }
            .keyboardShortcut(.delete)
            .disabled(model.current == nil)
            Divider()
            Button("All Notes") { model.section = .all }.keyboardShortcut("1")
            Button("Pinned") { model.section = .pinned }.keyboardShortcut("2")
            Button("Archive") { model.section = .archive }.keyboardShortcut("3")
        }
        CommandGroup(after: .toolbar) {
            Button("Bigger") { fontSize = min(fontSize + 1, EditorFont.sizes.upperBound) }
                .keyboardShortcut("=")
            Button("Smaller") { fontSize = max(fontSize - 1, EditorFont.sizes.lowerBound) }
                .keyboardShortcut("-")
            Button("Default Font Size") { fontSize = EditorFont.defaultSize }
                .keyboardShortcut("0")
            Divider()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        let raw = UserDefaults.standard.string(forKey: SettingsKey.appearance) ?? AppAppearance.system.rawValue
        (AppAppearance(rawValue: raw) ?? .system).apply()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
