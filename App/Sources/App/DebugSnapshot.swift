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
        // `-updateServer http://127.0.0.1:port/ -testUpdate YES` checks, shows the window, then installs.
        if defaults.bool(forKey: "testUpdate") {
            let updater = Updater.shared
            print("TEST update: running version \(Updater.currentVersion) from \(Bundle.main.bundlePath)")
            updater.check()
            for _ in 0..<40 where updater.phase == .checking { try? await Task.sleep(for: .seconds(0.25)) }
            print("TEST update phase: \(updater.phase)")
            try? await Task.sleep(for: .seconds(0.5))
            print("TEST update window in \(NSApp.effectiveAppearance.name.rawValue), icon style \(AppIconStyle.saved.rawValue), shown dark: \(AppIconStyle.shown.name() ?? "?")")
            if let window = updater.window, let view = window.contentView?.superview,
               let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path + "-update.png"))
            }
            if case .available(let info) = updater.phase, defaults.bool(forKey: "testUpdateInstall") {
                updater.startDownload(info)
                for _ in 0..<80 { try? await Task.sleep(for: .seconds(0.25)); print("TEST update phase: \(updater.phase)") }
            }
        }
        if defaults.bool(forKey: "testAppIcon") {
            let saved = UserDefaults.standard.string(forKey: SettingsKey.appIcon)
            for style in AppIconStyle.allCases + [.automatic] {
                style.apply()
                UserDefaults.standard.set(style.rawValue, forKey: SettingsKey.appIcon)
                let image = AppIconStyle.shown
                // Drawn as the app's own windows would draw it, in the app's appearance.
                let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 256, pixelsHigh: 256, bitsPerSample: 8, samplesPerPixel: 4,
                                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
                NSApp.effectiveAppearance.performAsCurrentDrawingAppearance {
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = rep.map { NSGraphicsContext(bitmapImageRep: $0)! }
                    image.draw(in: NSRect(x: 0, y: 0, width: 256, height: 256))
                    NSGraphicsContext.restoreGraphicsState()
                }
                let tile = rep?.colorAt(x: (rep?.pixelsWide ?? 0) / 2, y: (rep?.pixelsHigh ?? 0) * 15 / 100)
                print("TEST app icon \(style.rawValue) in \(NSApp.effectiveAppearance.name.rawValue): \(Int(image.size.width)) pt, tile top \(tile.map { String(format: "%.2f", $0.brightnessComponent) } ?? "-")")
                if let png = rep?.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: path + "-icon-\(style.rawValue).png"))
                }
            }
            UserDefaults.standard.set(saved, forKey: SettingsKey.appIcon)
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

        // The find bar, driven the way keys and menus drive it.
        let find = model.find
        let saved = (find.caseSensitive, find.wholeWord, find.regex)
        defer { (find.caseSensitive, find.wholeWord, find.regex) = saved }
        (find.caseSensitive, find.wholeWord, find.regex) = (false, false, false)
        var failures = 0
        func check(_ what: String, _ ok: Bool) {
            if !ok { failures += 1 }
            print("TEST \(ok ? "PASS" : "FAIL") \(what) [\(find.countText)] \(textView.selectedRange())")
        }
        func pause() async { try? await Task.sleep(for: .seconds(0.25)) }
        func press(_ title: String) async {
            guard let menu = NSApp.mainMenu?.items.compactMap(\.submenu).first(where: { $0.indexOfItem(withTitle: title) >= 0 }) else {
                check("menu \(title) exists", false); return
            }
            menu.update()
            menu.performActionForItem(at: menu.indexOfItem(withTitle: title))
            await pause()
        }
        func key(_ selector: Selector, in field: NSTextField?) async {
            (field?.currentEditor() as? NSTextView)?.doCommand(by: selector)
            await pause()
        }
        func type(_ text: String, in field: NSTextField?) async {
            window.makeFirstResponder(field)
            field?.currentEditor()?.selectAll(nil)
            (field?.currentEditor() as? NSTextView)?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
            await pause()
        }
        func select(_ text: String) {
            model.editor.focus()
            textView.setSelectedRange((textView.string as NSString).range(of: text))
        }
        func undo() async { window.firstResponder?.tryToPerform(Selector(("undo:")), with: nil); await pause() }
        let body = "One two three\none TWO three\ntwofold two\ncost: 10 EUR, 20 EUR\nhttps://cdn.example.com/a/1.ts\nhttps://cdn.example.com/a/2.ts\n"
        model.editor.focus()
        textView.insertText(body, replacementRange: NSRange(location: 0, length: (textView.string as NSString).length))
        await pause()

        textView.breakUndoCoalescing()
        textView.undoManager?.removeAllActions()

        // Undo must reach the saved note, not only the text on screen.
        for (name, range) in [("typing", NSRange(location: 3, length: 0)), ("replacing", NSRange(location: 4, length: 3))] {
            textView.breakUndoCoalescing()
            textView.insertText("XY", replacementRange: range)
            textView.breakUndoCoalescing()
            await pause()
            await undo()
            check("editor ⌘Z after \(name) is saved", textView.string == body && model.current?.body == body)
            window.firstResponder?.tryToPerform(Selector(("redo:")), with: nil); await pause()
            check("editor ⇧⌘Z after \(name) is saved", textView.string != body && model.current?.body == textView.string)
            await undo()
        }

        textView.setSelectedRange(NSRange(location: 4, length: 3))
        await press("Find…")
        check("⌘F takes the selection and the keyboard", find.text == "two" && model.editor.isInFindBar && !find.showsReplace)
        check("4 matches, first is current", find.countText == "1 of 4")
        await key(#selector(NSResponder.insertNewline(_:)), in: model.editor.findField)
        check("Return: next", find.countText == "2 of 4")
        await press("Find Previous"); await press("Find Previous")
        check("⇧⌘G twice goes around", find.countText == "4 of 4")
        find.caseSensitive = true; await pause()
        check("Aa", find.ranges.count == 3)
        find.wholeWord = true; await pause()
        check("W", find.ranges.count == 2)
        find.caseSensitive = false; find.wholeWord = false
        await press("Find and Replace…")
        check("⌥⌘F opens the second row", find.showsReplace && model.editor.replaceField != nil)
        if let a = model.editor.findField, let b = model.editor.replaceField {
            check("fields start together", abs(a.convert(a.bounds, to: nil).minX - b.convert(b.bounds, to: nil).minX) < 0.6)
        }
        await key(#selector(NSResponder.insertTab(_:)), in: model.editor.findField)
        check("Tab goes to Replace", model.editor.replaceField?.currentEditor() != nil)
        await type("2", in: model.editor.replaceField)
        find.replaceAll(); await pause()
        check("Replace All", textView.string.hasPrefix("One 2 three\none 2 three\n2fold 2\n") && find.countText == "No matches")
        check("saved in the note", model.current?.body == textView.string)
        await undo()
        check("one ⌘Z from the bar undoes it", textView.string == body && model.current?.body == body && find.ranges.count == 4)
        await type("https://cdn.example.com/a/", in: model.editor.findField)
        check("typing finds", find.countText == "1 of 2")
        await type("https://media.example.com/b/", in: model.editor.replaceField)
        await shoot("find-dark")
        await key(#selector(NSResponder.insertNewline(_:)), in: model.editor.replaceField)
        check("Return in Replace: one changed, next is current", textView.string.contains("media.example.com/b/1.ts") && textView.string.contains("cdn.example.com/a/2.ts") && find.countText == "1 of 1")
        await undo()
        check("⌘Z", textView.string == body && model.current?.body == body)
        find.regex = true
        await type("(\\d+) EUR", in: model.editor.findField)
        await type("€$1", in: model.editor.replaceField)
        find.replaceAll(); await pause()
        check("regular expression with $1", textView.string.contains("cost: €10, €20"))
        await undo()
        await type("(", in: model.editor.findField)
        check("broken expression is reported", find.isInvalid && !find.canReplace)
        find.regex = false
        model.editor.focus()
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        await type("three", in: model.editor.findField)
        await key(#selector(NSResponder.cancelOperation(_:)), in: model.editor.findField)
        check("Esc closes, match selected, editor has the keyboard", !find.isVisible && model.editor.isFocused && textView.selectedRange() == NSRange(location: 8, length: 5))
        await press("Find Next")
        check("⌘G without the bar", textView.selectedRange() == NSRange(location: 22, length: 5))
        textView.setSelectedRange(NSRange(location: 0, length: 20))
        await press("Find…")
        check("selection over two lines keeps the text", find.text == "three")
        if let other = model.items.first(where: { $0.id != model.current?.id }) { model.open(other.id); await pause() }
        check("another note: searched anew, bar stays", find.isVisible && find.ranges.allSatisfy { $0.location + $0.length <= (textView.string as NSString).length })
        find.close()
        await shoot("bar-closed")
        print("TEST find bar: \(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")")

        select("")
        await press("Find and Replace…")
        await type("a", in: model.editor.findField)
        NSApp.appearance = NSAppearance(named: .aqua)
        await shoot("find-light")
        find.close()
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
