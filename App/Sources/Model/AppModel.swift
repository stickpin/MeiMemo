import AppKit
import Observation

/// The state of the window: which notes are listed, which one is open, and the search.
@MainActor @Observable
final class AppModel {
    let db: DatabaseManager
    let editor = EditorBridge()
    let searchField = SearchFieldBridge()

    private(set) var items: [NoteListItem] = []
    private(set) var counts = NoteCounts()
    var section: NoteSection = .all { didSet { if section != oldValue { reload(keepSelectionVisible: true) } } }
    private(set) var tags: Set<NoteTag> = []
    private(set) var searchText = ""
    private(set) var query: SearchQuery?

    /// The note in the editor. Its body is the editor's text, saved after a pause in typing.
    private(set) var current: Note?
    private(set) var matchRanges: [NSRange] = []
    private(set) var currentMatch = 0
    var cursor = (line: 1, column: 1)
    private(set) var errorMessage: String?

    private var dirty = false
    private var saveTask: Task<Void, Never>?
    private static let saveDelay: Duration = .milliseconds(600)

    init(db: DatabaseManager) {
        self.db = db
        reload(keepSelectionVisible: false)
        if let first = items.first { open(first.id) }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveNow() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveNow() }
        }
    }

    // MARK: Listing

    func reload(keepSelectionVisible: Bool) {
        do {
            items = try db.notes(section: section, tags: tags, search: query)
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

    func toggleTag(_ tag: NoteTag) {
        if tags.contains(tag) { tags.remove(tag) } else { tags.insert(tag) }
        reload(keepSelectionVisible: true)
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
        if let previous = current, previous.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // A note left empty is dropped rather than kept as "Untitled".
            try? db.delete(id: previous.id)
            items.removeAll { $0.id == previous.id }
            counts = (try? db.counts()) ?? counts
        }
        current = id.flatMap { id in items.first { $0.id == id }?.note ?? (try? db.note(id: id)) ?? nil }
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
        saveNow()
        if section == .archive { section = .all }
        var note = Note()
        if tags.count == 1 { note.colorTag = tags.first?.rawValue }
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
        guard dirty, let note = current else { return }
        dirty = false
        do {
            try db.updateBody(id: note.id, body: note.body, at: note.updatedAt)
        } catch {
            report(error)
        }
        reload(keepSelectionVisible: false)
    }

    private func mutateCurrent(_ change: (inout Note) -> Void) {
        saveNow()
        guard var note = current else { return }
        change(&note)
        current = note
        do { try db.update(note) } catch { report(error) }
        reload(keepSelectionVisible: false)
    }

    func togglePin() {
        mutateCurrent { $0.pinnedAt = $0.pinnedAt == nil ? Date() : nil }
    }

    func setTag(_ tag: NoteTag?) {
        mutateCurrent { $0.colorTag = tag?.rawValue }
    }

    /// Archives the open note (or brings it back from the archive) and opens the next one.
    func toggleArchive() {
        guard let note = current else { return }
        let index = items.firstIndex { $0.id == note.id }
        mutateCurrent { $0.archivedAt = $0.archivedAt == nil ? Date() : nil }
        guard !items.contains(where: { $0.id == note.id }) else { return }
        current = nil
        if let index, !items.isEmpty { open(items[min(index, items.count - 1)].id) } else { open(nil) }
    }

    func deletePermanently() {
        guard let note = current else { return }
        let alert = NSAlert()
        alert.messageText = "Delete “\(note.title)” permanently?"
        alert.informativeText = "This cannot be undone."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        alert.buttons[0].hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let index = items.firstIndex { $0.id == note.id }
        dirty = false
        saveTask?.cancel()
        do { try db.delete(id: note.id) } catch { report(error) }
        current = nil
        reload(keepSelectionVisible: false)
        if let index, !items.isEmpty { open(items[min(index, items.count - 1)].id) } else { open(nil) }
    }

    func importNotes(_ notes: [Note]) {
        guard !notes.isEmpty else { return }
        saveNow()
        do { try db.insert(notes) } catch { return report(error) }
        section = .all
        reload(keepSelectionVisible: false)
        open(notes.max { $0.updatedAt < $1.updatedAt }?.id)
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

    private func report(_ error: Error) {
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

    /// Standard find bar actions (Find…, Find Next, …), by `NSFindPanelAction` tag.
    func findBar(_ action: NSFindPanelAction) {
        guard let textView else { return }
        let item = NSMenuItem()
        item.tag = Int(action.rawValue)
        textView.performFindPanelAction(item)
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
