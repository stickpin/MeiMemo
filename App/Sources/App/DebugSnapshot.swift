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
        if defaults.bool(forKey: "testMenuKeys") {
            for item in NSApp.mainMenu?.items.flatMap({ $0.submenu?.items ?? [] }) ?? [] where item.title.hasPrefix("Delete") || item.title.contains("Archive") {
                print("TEST menu \(item.title) key=\(item.keyEquivalent.unicodeScalars.map { String($0.value, radix: 16) }) mods=\(item.keyEquivalentModifierMask.rawValue)")
            }
            try? await Task.sleep(for: .seconds(1)); if let w = NSApp.windows.first(where: { $0.title == "MeiMemo" }) { print("TEST frame \(NSStringFromRect(w.frame)) screen=\(w.screen?.localizedName ?? "-")") }
        }
        if defaults.bool(forKey: "testScrollers"), let w = NSApp.windows.first(where: { $0.title == "MeiMemo" }) {
            func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
            for sv in all(w.contentView!).compactMap({ $0 as? NSScrollView }) {
                print("TEST scroller \(type(of: sv.verticalScroller.map { $0 } as Any)) width=\(sv.verticalScroller?.frame.width ?? 0) style=\(sv.scrollerStyle.rawValue)")
            }
        }
        if defaults.bool(forKey: "testFind") { await findAndHighlights(model: model, path: path) }
        if let pw = defaults.string(forKey: "testSettingsLock") {
            await settingsTabsAcrossLock(password: pw, model: model, path: path)
        }
        if defaults.bool(forKey: "testSettingsSizes") {
            if let appMenu = NSApp.mainMenu?.items.first?.submenu,
               let index = appMenu.items.firstIndex(where: { $0.title.hasPrefix("Settings") }) {
                appMenu.performActionForItem(at: index)
            }
            for tab in ["general", "tags", "security", "sync", "general"] {
                UserDefaults.standard.set(tab, forKey: "settingsTab")
                try? await Task.sleep(for: .seconds(1))
                if let w = NSApp.windows.first(where: { $0.isVisible && $0.title != "MeiMemo" && !$0.title.isEmpty }) {
                    func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
                    let scrolls = all(w.contentView!).compactMap { $0 as? NSScrollView }.map { sv in
                        "\(Int(sv.documentView?.frame.height ?? 0))/\(Int(sv.contentView.bounds.height))"
                    }
                    print("TEST settings \(tab): \(Int(w.frame.width))x\(Int(w.frame.height)) scroll content/visible: \(scrolls)")
                    if let view = w.contentView?.superview, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                        view.cacheDisplay(in: view.bounds, to: rep)
                        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path + "-\(tab).png"))
                    }
                }
            }
        }
        if let pw = defaults.string(forKey: "testSettingsPassword") {
            await typePasswordInSettings(pw, model: model)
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
              let view = window.contentView?.superview else {
            print("TEST no visible window: \(NSApp.windows.map { "\($0.title) visible=\($0.isVisible)" })")
            if defaults.bool(forKey: "snapshotQuit") { NSApp.terminate(nil) }
            return
        }
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        if defaults.bool(forKey: "snapshotQuit") { NSApp.terminate(nil) }
    }

    /// What the window really shows on screen (cacheDisplay would draw everything anew and hide
    /// a missing redraw). An app may capture its own windows without permission.
    static func screenImage(of window: NSWindow) -> NSBitmapImageRep? {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        let capture = unsafeBitCast(symbol, to: Capture.self)
        return capture(.null, 8, UInt32(window.windowNumber), 1)
            .map { NSBitmapImageRep(cgImage: $0.takeRetainedValue()) }
    }

    /// Search highlights appear and go away again; the selection becomes the text to find.
    static func findAndHighlights(model: AppModel, path: String) async {
        guard let textView = model.editor.textView, let window = textView.window else { return }
        func shoot(_ step: String) async {
            try? await Task.sleep(for: .seconds(1))
            guard let rep = screenImage(of: window) else { print("TEST \(step): no screen image"); return }
            var hits = 0
            for y in stride(from: 150, to: rep.pixelsHigh, by: 2) {
                for x in stride(from: 100, to: rep.pixelsWide * 6 / 10, by: 2) {
                    guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                    if c.redComponent - c.blueComponent > 0.1 { hits += 1 }
                }
            }
            print("TEST \(step): highlighted pixels \(hits)")
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path + "-\(step).png"))
        }
        await shoot("start")
        model.setSearchText("proxy")
        await shoot("searching")
        model.setSearchText("")
        await shoot("cleared")

        // Find bar. The find text is shared by all apps, so put it back afterwards.
        let shared = NSPasteboard(name: .find)
        let before = shared.string(forType: .string)
        defer {
            shared.clearContents()
            if let before { shared.setString(before, forType: .string) }
        }
        func fields(_ v: NSView) -> [NSTextField] { v.subviews.flatMap { [$0 as? NSTextField].compactMap { $0 } + fields($0) } }
        func press(_ title: String, _ step: String) async {
            let items = NSApp.mainMenu?.items.compactMap(\.submenu) ?? []
            guard let menu = items.first(where: { $0.indexOfItem(withTitle: title) >= 0 }) else { print("TEST no menu \(title)"); return }
            menu.update()
            menu.performActionForItem(at: menu.indexOfItem(withTitle: title))
            try? await Task.sleep(for: .seconds(0.8))
            let texts = fields(textView.enclosingScrollView!.findBarView ?? NSView()).filter { $0.isEditable && !$0.isHiddenOrHasHiddenAncestor }.map(\.stringValue)
            print("TEST \(step): find bar \(model.editor.isFindBarVisible), fields \(texts), selection \(textView.selectedRange())")
        }
        func select(_ text: String) {
            model.editor.focus()
            textView.setSelectedRange((textView.string as NSString).range(of: text))
        }
        select("server_name")
        await press("Find…", "find selection")
        select("listen")
        await press("Find…", "find another selection, bar open")
        textView.enclosingScrollView?.isFindBarVisible = false
        select("proxy")
        await press("Find and Replace…", "replace selection")
        print("TEST focus: in note \(model.editor.isInNote), key window \(window.isKeyWindow), responder \(window.firstResponder.map { String(describing: type(of: $0)) } ?? "-")")
        await press("Find Next", "next match from the find bar")
        await press("Find Next", "and the next")
        model.editor.focus()
        await press("Find Next", "next match from the text")
        await press("Find Previous", "previous match from the text")
        await shoot("replace")
        select("{\n")
        await press("Find…", "selection over two lines keeps the text")
        textView.enclosingScrollView?.isFindBarVisible = false
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        model.editor.focus()
        await press("Find…", "no selection keeps the text")
        textView.enclosingScrollView?.isFindBarVisible = false
    }

    /// Prints the Settings tabs before locking, while locked and after unlocking.
    static func settingsTabsAcrossLock(password: String, model: AppModel, path: String) async {
        func show(_ step: String) async {
            if let menu = NSApp.mainMenu?.items.first?.submenu,
               let index = menu.items.firstIndex(where: { $0.title.hasPrefix("Settings") }) {
                menu.performActionForItem(at: index)
            }
            try? await Task.sleep(for: .seconds(1))
            guard let w = NSApp.windows.first(where: { $0.isVisible && $0.toolbar?.items.isEmpty == false && $0.title != "MeiMemo" }) else {
                print("TEST tabs \(step): no Settings window"); return
            }
            let tabs = (w.toolbar?.items ?? []).map { "\($0.label.isEmpty ? "(empty)" : $0.label):\($0.image == nil ? "no icon" : "icon")" }
            print("TEST tabs \(step): \(tabs)")
            if let view = w.contentView?.superview, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path + "-\(step).png"))
            }
        }
        await show("before")
        model.lockNow()
        try? await Task.sleep(for: .seconds(0.5))
        await show("locked")
        do { try model.unlock(password: password) } catch { print("TEST ERROR: \(error)") }
        await show("unlocked")
    }

    /// Opens Settings › Password, types into the password fields like a keyboard would, and
    /// clicks Set Password.
    static func typePasswordInSettings(_ pw: String, model: AppModel) async {
        UserDefaults.standard.set("security", forKey: "settingsTab")
        if let appMenu = NSApp.mainMenu?.items.first?.submenu,
           let index = appMenu.items.firstIndex(where: { $0.title.hasPrefix("Settings") }) {
            appMenu.performActionForItem(at: index)
        }
        try? await Task.sleep(for: .seconds(1.5))
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.title == "Password" }) else {
            print("TEST no Settings window: \(NSApp.windows.map(\.title))"); return
        }
        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
        let views = all(window.contentView!)
        let fields = views.compactMap { $0 as? NSSecureTextField }
        print("TEST password fields: \(fields.count)")
        for field in fields {
            window.makeFirstResponder(field)
            (window.fieldEditor(true, for: field) as? NSTextView)?.insertText(pw, replacementRange: NSRange(location: NSNotFound, length: 0))
            try? await Task.sleep(for: .seconds(0.2))
        }
        try? await Task.sleep(for: .seconds(0.3))
        // Return in the window presses the default button (Set Password).
        window.makeFirstResponder(fields.last)
        if let editor = window.fieldEditor(false, for: fields.last) as? NSTextView { editor.doCommand(by: #selector(NSResponder.insertNewline(_:))) }
        try? await Task.sleep(for: .seconds(0.5))
        let buttons = views.compactMap { $0 as? NSButton }.map(\.title).filter { !$0.isEmpty }
        print("TEST buttons: \(buttons)")
        if !model.lock.hasPassword, let button = views.compactMap({ $0 as? NSButton }).first(where: { $0.title == "Set Password" }) {
            print("TEST clicking Set Password, enabled=\(button.isEnabled)")
            button.performClick(nil)
            try? await Task.sleep(for: .seconds(2))
        }
        print("TEST after Settings: hasPassword=\(model.lock.hasPassword)")
    }
}
#endif
