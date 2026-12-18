import AppKit
import SwiftUI

@main
struct MeiMemoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model: AppModel
    @AppStorage(SettingsKey.fontSize) private var fontSize = EditorFont.defaultSize

    init() {
        let db: DatabaseManager
        do {
            // `-databasePath <file>` on the command line opens another database (demos, testing).
            let custom = UserDefaults.standard.string(forKey: "databasePath").map { URL(fileURLWithPath: $0) }
            db = try DatabaseManager(url: custom ?? DatabaseManager.defaultURL())
        } catch {
            let alert = NSAlert()
            alert.messageText = "MeiMemo cannot open its notes database"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            fatalError("Database: \(error)")
        }
        _model = State(initialValue: AppModel(db: db))
    }

    var body: some Scene {
        Window("MeiMemo", id: "main") {
            MainView(model: model)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 760)
        .commands { commands }

        Settings {
            SettingsView()
        }
    }

    @CommandsBuilder private var commands: some Commands {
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
            Button(model.current?.isArchived == true ? "Move Out of Archive" : "Archive") {
                // In the editor ⌘⌫ keeps its usual meaning (delete to the start of the line).
                if model.editor.isFocused {
                    model.editor.textView?.doCommand(by: #selector(NSResponder.deleteToBeginningOfLine(_:)))
                } else {
                    model.toggleArchive()
                }
            }
            .keyboardShortcut(.delete)
            .disabled(model.current == nil)
            Menu("Tag") {
                ForEach(NoteTag.allCases) { tag in
                    Button(tag.name) { model.setTag(tag) }
                }
                Divider()
                Button("No Tag") { model.setTag(nil) }
            }
            .disabled(model.current == nil)
            if model.current?.isArchived == true {
                Button("Delete Permanently…") { model.deletePermanently() }
            }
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
