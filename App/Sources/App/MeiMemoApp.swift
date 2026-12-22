import AppKit
import SwiftUI

@main
struct MeiMemoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage(Updater.automaticKey) private var checkForUpdates = true
    @State private var model: AppModel
    @AppStorage(SettingsKey.fontSize) private var fontSize = EditorFont.defaultSize

    init() {
        #if DEBUG
        SelfTest.runIfRequested()
        #endif
        WindowFrameKeeper.prepare()
        if !UserDefaults.standard.bool(forKey: "keysMovedFromKeychain"), UserDefaults.standard.string(forKey: "databasePath") == nil {
            KeychainKey.removeOldKeychainItems()
            UserDefaults.standard.set(true, forKey: "keysMovedFromKeychain")
        }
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

    /// ⌘G follows the find bar while it is open in the note, otherwise the search of all notes.
    private var findsInNote: Bool {
        model.editor.isInNote && (model.query == nil || model.find.isVisible)
    }

    @CommandsBuilder private var commands: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About MeiMemo") { AboutPanel.show() }
            Button("Check for Updates…") { Updater.shared.check() }
            Toggle("Check for Updates Automatically", isOn: $checkForUpdates)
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
                if model.editor.isInNote { model.find.show(replace: false) } else { model.searchField.focus() }
            }
            .keyboardShortcut("f")
            Button("Find and Replace…") { model.find.show(replace: true) }
                .keyboardShortcut("f", modifiers: [.command, .option])
                .disabled(model.current == nil)
            Button("Find Next") {
                if findsInNote { model.find.step(1) } else { model.showMatch(offset: 1) }
            }
            .keyboardShortcut("g")
            Button("Find Previous") {
                if findsInNote { model.find.step(-1) } else { model.showMatch(offset: -1) }
            }
            .keyboardShortcut("g", modifiers: [.command, .shift])
            Button("Use Selection for Find") { model.find.useSelection() }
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
                // In the find bar ⌘⌫ clears the field, as in any text field.
                if model.editor.isInFindBar {
                    NSApp.sendAction(#selector(NSResponder.deleteToBeginningOfLine(_:)), to: nil, from: nil)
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
        AppIconStyle.applySaved()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Updater.shared.startBackgroundChecks()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
