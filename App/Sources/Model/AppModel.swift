import AppKit
import Observation

/// The state of the window: which notes are listed, which one is open, the search, the lock
/// and sync.
@MainActor @Observable
final class AppModel {
    /// The open database; nil while the notes are locked.
    private(set) var db: DatabaseManager?
    let lock = LockController()
    let sync = SyncEngine()
    let editor = EditorBridge()
    let searchField = SearchFieldBridge()

    private(set) var items: [NoteListItem] = []
    private(set) var counts = NoteCounts()
    private(set) var tags: [Tag] = []
    var section: NoteSection = .all { didSet { if section != oldValue { reload(keepSelectionVisible: true) } } }
    private(set) var tagFilter: Set<Int64> = []
    private(set) var searchText = ""
    private(set) var query: SearchQuery?

    /// The note in the editor. Its body is the editor's text, saved after a pause in typing.
    private(set) var current: Note?
    /// Goes up when the open note is replaced from outside the editor (sync), so the editor reloads.
    private(set) var editorRevision = 0
    private(set) var matchRanges: [NSRange] = []
    private(set) var currentMatch = 0
    var cursor = (line: 1, column: 1)
    private(set) var errorMessage: String?

    private var dirty = false
    private var saveTask: Task<Void, Never>?
    private static let saveDelay: Duration = .milliseconds(600)

    init() {
        if !lock.hasPassword {
            do {
                try openDatabase(key: nil)
            } catch {
                Self.fatal(error)
            }
        }
        lock.onAutoLock = { [weak self] in self?.lockNow() }
        lock.startWatching()
        for name in [NSApplication.willTerminateNotification, NSApplication.didResignActiveNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.saveNow() }
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.sync.schedule(self)
            }
        }
    }

    private static func fatal(_ error: Error) -> Never {
        let alert = NSAlert()
        alert.messageText = "MeiMemo cannot open its notes database"
        alert.informativeText = error.localizedDescription
        alert.runModal()
        fatalError("Database: \(error)")
    }

    // MARK: Database lifecycle

    private func openDatabase(key: Data?) throws {
        db = try DatabaseManager(url: DatabaseManager.defaultURL(), key: key)
        if let cutoff = SyncEngine.markerCutoff { try? db?.purgeTombstones(before: cutoff) }
        reloadTags()
        reload(keepSelectionVisible: false)
        if let first = items.first { open(first.id) }
        sync.start(self)
    }

    private func closeDatabase() throws {
        saveNow()
        sync.stop()
        current = nil
        items = []
        counts = NoteCounts()
        tags = []
        matchRanges = []
        dirty = false
        if let db { try db.dbQueue.close() }
        db = nil
        editorRevision += 1
    }

    // MARK: Lock

    var isLocked: Bool { lock.isLocked }

    func unlock(password: String) throws {
        guard let vault = lock.vault else { return }
        try open(with: try vault.unwrap(password: password))
    }

    func unlockWithTouchID() async {
        guard let key = await lock.keyWithTouchID() else { return }
        do { try open(with: key) } catch { report(error) }
    }

    private func open(with key: Data) throws {
        lock.unlocked(with: key)
        do {
            try openDatabase(key: key)
        } catch {
            lock.locked()
            throw error
        }
        lock.noteActivity()
    }

    func lockNow() {
        guard lock.hasPassword, !lock.isLocked else { return }
        sync.run(self)
        try? closeDatabase()
        lock.locked()
        NSApp.windows.filter { $0.identifier?.rawValue.contains("Settings") == true || $0.title.contains("Settings") }
            .forEach { $0.close() }
    }

    /// Sets the first password (encrypting the database) or replaces it.
    func setPassword(_ password: String, current old: String?) throws {
        if let vault = lock.vault {
            // Change: same key, wrapped with the new password.
            let key = try vault.unwrap(password: old ?? "")
            let new = try Vault(key: key, password: password)
            try lock.setVault(new, key: key)
            if sync.isEnabled, FileManager.default.fileExists(atPath: SyncEngine.vaultURL.path) {
                try new.save(to: SyncEngine.vaultURL)
            }
            return
        }
        // First password. A Mac that already syncs with a protected iCloud copy keeps that key.
        let syncKey = KeychainKey.sync.load()
        let cloud = Vault.load(from: SyncEngine.vaultURL)
        let key = (sync.isEnabled && syncKey != nil && cloud?.keyID == syncKey.map(Vault.keyID)) ? syncKey! : try Vault.newKey()
        let url = try DatabaseManager.defaultURL()
        try closeDatabase()
        do {
            try DatabaseManager.convert(at: url, from: nil, to: key)
        } catch {
            try? openDatabase(key: nil)
            throw error
        }
        let vault = try Vault(key: key, password: password)
        try lock.setVault(vault, key: key)
        KeychainKey.sync.delete()
        // Same key as the iCloud copy (this Mac already synced with it): the new password applies there too.
        if sync.isEnabled, cloud?.keyID == vault.keyID { try vault.save(to: SyncEngine.vaultURL) }
        try openDatabase(key: key)
    }

    /// Turns the password off: the database is decrypted. The iCloud copy stays protected.
    func removePassword(_ password: String) throws {
        guard let vault = lock.vault else { return }
        let key = try vault.unwrap(password: password)
        let url = try DatabaseManager.defaultURL()
        try closeDatabase()
        do {
            try DatabaseManager.convert(at: url, from: key, to: nil)
        } catch {
            try? openDatabase(key: key)
            throw error
        }
        if FileManager.default.fileExists(atPath: SyncEngine.vaultURL.path) { KeychainKey.sync.save(key) }
        try lock.removeVault()
        lock.locked()
        try openDatabase(key: nil)
    }

    /// The key for the sync files, decided by the vault in iCloud Drive.
    func syncKey() throws -> Data? {
        let cloud = Vault.load(from: SyncEngine.vaultURL)
        if let cloud {
            if let key = lock.key, Vault.keyID(of: key) == cloud.keyID {
                if lock.vault != cloud { lock.adoptVault(cloud) }   // password changed on another Mac
                return key
            }
            if !lock.hasPassword, let key = KeychainKey.sync.load(), Vault.keyID(of: key) == cloud.keyID { return key }
            throw SyncEngine.SyncError.needsPassword
        }
        if let key = lock.key, let vault = lock.vault {
            // This Mac has a password and the iCloud copy not yet: protect it, rewrite every file.
            try vault.save(to: SyncEngine.vaultURL)
            try db?.resetSyncState()
            return key
        }
        return nil
    }

    /// Joins an iCloud copy protected by a password (set on another Mac).
    func joinProtectedSync(password: String) throws {
        guard let cloud = Vault.load(from: SyncEngine.vaultURL) else { return }
        let key = try cloud.unwrap(password: password)
        if let oldKey = lock.key {
            // This Mac had its own password: switch the database to the iCloud key and password.
            let url = try DatabaseManager.defaultURL()
            try closeDatabase()
            do {
                try DatabaseManager.convert(at: url, from: oldKey, to: key)
            } catch {
                try? openDatabase(key: oldKey)
                throw error
            }
            try lock.setVault(cloud, key: key)
            try openDatabase(key: key)
        } else {
            KeychainKey.sync.save(key)
        }
        try db?.resetSyncState()
        sync.run(self)
    }

    func setSyncEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: SyncEngine.enabledKey)
        if on {
            try? db?.resetSyncState()
            sync.start(self)
        } else {
            sync.stop()
        }
    }

    func didSyncChanges() {
        reloadTags()
        let wasCurrent = current?.id
        reload(keepSelectionVisible: false)
        if let id = wasCurrent, !dirty {
            if let fresh = try? db?.note(id: id) {
                if fresh.body != current?.body { editorRevision += 1 }
                current = fresh
                updateMatches(resetCurrent: false)
            } else {
                current = nil
                if let first = items.first { open(first.id) }
            }
        }
    }

    // MARK: Listing

    func reload(keepSelectionVisible: Bool) {
        guard let db else { return }
        do {
            items = try db.notes(section: section, tags: tagFilter, search: query)
            counts = try db.counts()
        } catch {
            report(error)
        }
        // Keep the open note's in-memory body in the list (it may not be saved yet).
        if let current, let i = items.firstIndex(where: { $0.id == current.id }) {
            items[i].note = current
        }
        if keepSelectionVisible, let id = current?.id, !items.contains(where: { $0.id == id }) {
            if let first = items.first { open(first.id) } else { open(nil) }
        }
    }

    private func reloadTags() {
        tags = (try? db?.tags()) ?? []
        tagFilter = tagFilter.filter { id in tags.contains { $0.id == id } }
    }

    func tag(id: Int64?) -> Tag? { id.flatMap { id in tags.first { $0.id == id } } }

    func toggleTagFilter(_ tag: Tag) {
        if tagFilter.contains(tag.id) { tagFilter.remove(tag.id) } else { tagFilter.insert(tag.id) }
        reload(keepSelectionVisible: true)
    }

    func saveTags(_ newTags: [Tag]) {
        guard let db else { return }
        saveNow()
        do { try db.saveTags(newTags, changedAt: Date()) } catch { report(error) }
        reloadTags()
        if let id = current?.id { current = try? db.note(id: id) }
        reload(keepSelectionVisible: true)
        sync.schedule(self)
    }

    func setSearchText(_ text: String) {
        guard text != searchText else { return }
        searchText = text
        query = SearchQuery(text)
        reload(keepSelectionVisible: query != nil)
        // While searching, the editor shows the best match unless the open note matches too.
        if query != nil, let first = items.first, current.map({ id in !items.contains { $0.id == id.id } }) ?? true {
            open(first.id)
        }
        updateMatches(resetCurrent: true)
    }

    var resultCountText: String {
        let n = items.count
        if query != nil { return n == 1 ? "1 note matches" : "\(n) notes match" }
        return n == 1 ? "1 note" : "\(n) notes"
    }

    // MARK: Opening

    func open(_ id: UUID?) {
        guard id != current?.id else { return }
        saveNow()
        if let previous = current, let db, previous.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // A note left empty is dropped rather than kept as "Untitled".
            try? db.delete(id: previous.id)
            items.removeAll { $0.id == previous.id }
            counts = (try? db.counts()) ?? counts
        }
        current = id.flatMap { id in items.first { $0.id == id }?.note ?? (try? db?.note(id: id)) ?? nil }
        cursor = (1, 1)
        updateMatches(resetCurrent: true)
    }

    func moveSelection(by delta: Int) {
        guard !items.isEmpty else { return }
        let index = current.flatMap { c in items.firstIndex { $0.id == c.id } }
        let next = index.map { min(max($0 + delta, 0), items.count - 1) } ?? (delta > 0 ? 0 : items.count - 1)
        open(items[next].id)
    }

    /// Return in the search field: go to the editor, at the first match.
    func openSelectedInEditor() {
        guard current != nil else { return }
        editor.focus()
        if !matchRanges.isEmpty {
            currentMatch = 0
            editor.reveal(matchRanges[0], select: true)
        }
    }

    // MARK: Editing

    func newNote() {
        guard let db else { return }
        saveNow()
        if section == .archive { section = .all }
        var note = Note()
        if tagFilter.count == 1 { note.tagID = tagFilter.first }
        do {
            try db.insert(note)
        } catch {
            return report(error)
        }
        if query != nil { setSearchText("") }
        note.updatedAt = Date()
        reload(keepSelectionVisible: false)
        if !items.contains(where: { $0.id == note.id }) { items.insert(NoteListItem(note: note), at: 0) }
        open(note.id)
        editor.focus()
    }

    /// Called by the editor for every change.
    func bodyDidChange(_ body: String) {
        guard var note = current else { return }
        note.body = body
        note.updatedAt = Date()
        note.changedAt = note.updatedAt
        current = note
        if let i = items.firstIndex(where: { $0.id == note.id }) { items[i].note = note }
        dirty = true
        updateMatches(resetCurrent: false)
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: Self.saveDelay)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        guard dirty, let note = current, let db else { return }
        dirty = false
        do {
            try db.updateBody(id: note.id, body: note.body, at: note.updatedAt)
        } catch {
            report(error)
        }
        reload(keepSelectionVisible: false)
        sync.schedule(self)
    }

    private func mutate(_ id: UUID? = nil, _ change: (inout Note) -> Void) {
        saveNow()
        guard let db, let target = id ?? current?.id,
              var note = (target == current?.id ? current : nil) ?? (try? db.note(id: target)) else { return }
        change(&note)
        note.changedAt = Date()
        if note.id == current?.id { current = note }
        do { try db.update(note) } catch { report(error) }
        reload(keepSelectionVisible: false)
        sync.schedule(self)
    }

    func togglePin(_ id: UUID? = nil) {
        mutate(id) { $0.pinnedAt = $0.pinnedAt == nil ? Date() : nil }
    }

    func setTag(_ tag: Tag?, for id: UUID? = nil) {
        mutate(id) { $0.tagID = tag?.id }
    }

    /// Archives a note (or brings it back from the archive). If it was open, opens the next one.
    func toggleArchive(_ id: UUID? = nil) {
        guard let target = id ?? current?.id else { return }
        let index = items.firstIndex { $0.id == target }
        mutate(target) { $0.archivedAt = $0.archivedAt == nil ? Date() : nil }
        guard target == current?.id, !items.contains(where: { $0.id == target }) else { return }
        current = nil
        if let index, !items.isEmpty { open(items[min(index, items.count - 1)].id) } else { open(nil) }
    }

    /// Deletes a note for good, after asking.
    func delete(_ id: UUID? = nil) {
        guard let db, let target = id ?? current?.id,
              let note = items.first(where: { $0.id == target })?.note ?? (try? db.note(id: target)) else { return }
        let alert = NSAlert()
        alert.messageText = "Delete “\(note.title)”?"
        alert.informativeText = "The note is deleted for good" + (sync.isEnabled ? ", also on your other Macs." : ".")
            + " To keep it out of the way instead, archive it (⌃⌘A)."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        alert.buttons[0].hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let index = items.firstIndex { $0.id == target }
        if target == current?.id {
            dirty = false
            saveTask?.cancel()
        }
        do { try db.delete(id: target) } catch { report(error) }
        reload(keepSelectionVisible: false)
        if target == current?.id {
            current = nil
            if let index, !items.isEmpty { open(items[min(index, items.count - 1)].id) } else { open(nil) }
        }
        sync.schedule(self)
    }

    func importNotes(_ notes: [Note]) {
        guard !notes.isEmpty, let db else { return }
        saveNow()
        do { try db.insert(notes) } catch { return report(error) }
        section = .all
        reload(keepSelectionVisible: false)
        open(notes.max { $0.updatedAt < $1.updatedAt }?.id)
        sync.schedule(self)
    }

    // MARK: Matches in the editor

    private func updateMatches(resetCurrent: Bool) {
        guard let query, let body = current?.body else {
            matchRanges = []
            currentMatch = 0
            return
        }
        matchRanges = query.ranges(in: body)
        if resetCurrent || currentMatch >= matchRanges.count { currentMatch = 0 }
    }

    func showMatch(offset: Int) {
        guard !matchRanges.isEmpty else { return }
        currentMatch = (currentMatch + offset + matchRanges.count) % matchRanges.count
        editor.reveal(matchRanges[currentMatch], select: false)
    }

    // MARK: Errors

    func report(_ error: Error) {
        errorMessage = error.localizedDescription
        NSLog("MeiMemo: \(error)")
    }

    func clearError() { errorMessage = nil }
}

/// Lets the model reach the editor's text view (focus, scrolling) without owning it.
@MainActor
final class EditorBridge {
    weak var textView: NSTextView?

    var isFocused: Bool {
        guard let textView, let window = textView.window else { return false }
        return window.firstResponder === textView
    }

    func focus() {
        guard let textView else { return }
        textView.window?.makeFirstResponder(textView)
    }

    func reveal(_ range: NSRange, select: Bool) {
        guard let textView, range.location + range.length <= (textView.string as NSString).length else { return }
        if select { textView.setSelectedRange(NSRange(location: range.location, length: 0)) }
        textView.scrollRangeToVisible(range)
        textView.showFindIndicator(for: range)
    }

    /// The editor or its find bar has the keyboard.
    var isInNote: Bool {
        guard let textView, let scrollView = textView.enclosingScrollView,
              let responder = textView.window?.firstResponder as? NSView else { return false }
        return responder.isDescendant(of: scrollView)
    }

    var isFindBarVisible: Bool { textView?.enclosingScrollView?.isFindBarVisible ?? false }

    /// Opens the find bar, looking for the selected text if there is any (within one line).
    /// With the cursor in the find bar itself, what was typed there stays.
    func showFind(replace: Bool) {
        guard let textView else { return }
        let selected = (textView.string as NSString).substring(with: textView.selectedRange())
        if !selected.isEmpty, !selected.contains(where: \.isNewline), isFocused || !isInNote {
            findBar(.setSearchString)
        }
        findBar(replace ? .showReplaceInterface : .showFindInterface)
    }

    /// Standard find bar actions (Find Next, …).
    func findBar(_ action: NSTextFinder.Action) {
        guard let textView else { return }
        let item = NSMenuItem()
        item.tag = action.rawValue
        textView.performTextFinderAction(item)
    }
}

/// Lets menu commands focus the search field.
@MainActor
final class SearchFieldBridge {
    weak var field: NSSearchField?

    func focus() {
        guard let field else { return }
        field.window?.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }
}
