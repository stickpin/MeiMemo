#if DEBUG
import AppKit

/// Debug builds only: `-snapshotPath out.png [-demoSearch text] [-snapshotQuit YES]` renders
/// the window into a PNG after launch (README screenshots without screen-recording access).
@MainActor
enum DebugSnapshot {
    static func runIfRequested(model: AppModel) async {
        let defaults = UserDefaults.standard
        guard let path = defaults.string(forKey: "snapshotPath") else { return }
        try? await Task.sleep(for: .seconds(1.5))
        // Scripted password and sync steps, for testing without clicking.
        do {
            if let pw = defaults.string(forKey: "testUnlock") { try model.unlock(password: pw) }
            if let pw = defaults.string(forKey: "testSetPassword") { try model.setPassword(pw, current: nil) }
            if let change = defaults.string(forKey: "testChangePassword")?.split(separator: ":").map(String.init), change.count == 2 {
                try model.setPassword(change[1], current: change[0])
            }
            if let pw = defaults.string(forKey: "testJoin") {
                model.sync.run(model)
                try model.joinProtectedSync(password: pw)
            }
        } catch {
            print("TEST ERROR: \(error.localizedDescription)")
        }
        model.sync.run(model)
        print("TEST locked=\(model.isLocked) hasPassword=\(model.lock.hasPassword) notes=\(model.items.count) sync=\(model.sync.statusText)")
        if let search = defaults.string(forKey: "demoSearch") {
            model.searchField.focus()
            model.setSearchText(search)
            try? await Task.sleep(for: .seconds(0.3))
            model.searchField.field?.stringValue = search
            if let r = model.matchRanges.first { model.editor.textView?.setSelectedRange(NSRange(location: r.location, length: 0)) }
            model.searchField.focus()
        }
        try? await Task.sleep(for: .seconds(1.2))
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }),
              let view = window.contentView?.superview else { return }
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        if defaults.bool(forKey: "snapshotQuit") { NSApp.terminate(nil) }
    }
}
#endif
