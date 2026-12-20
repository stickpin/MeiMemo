import AppKit
import Observation

/// What the find bar looks for, as a pure function of the text, so it can be tested.
struct FindPattern: Equatable {
    var text = ""
    var caseSensitive = false
    var wholeWord = false
    var regex = false

    /// nil when there is nothing to look for; throws when the regular expression is not valid.
    func expression() throws -> NSRegularExpression? {
        guard !text.isEmpty else { return nil }
        var pattern = regex ? text : NSRegularExpression.escapedPattern(for: text)
        if regex { _ = try NSRegularExpression(pattern: pattern) }   // before wrapping: "a)(b" must not pass
        if wholeWord { pattern = "(?<!\\w)(?:\(pattern))(?!\\w)" }
        var options: NSRegularExpression.Options = [.anchorsMatchLines]
        if !caseSensitive { options.insert(.caseInsensitive) }
        return try NSRegularExpression(pattern: pattern, options: options)
    }

    /// Every match that covers some text. Stops after half a second: a careless regular
    /// expression can take practically forever.
    func matches(in string: String) throws -> (results: [NSTextCheckingResult], complete: Bool) {
        guard let expression = try expression() else { return ([], true) }
        var results: [NSTextCheckingResult] = []
        var complete = true
        let deadline = Date().addingTimeInterval(0.5)
        expression.enumerateMatches(in: string, options: .reportProgress,
                                    range: NSRange(location: 0, length: (string as NSString).length)) { result, _, stop in
            if let result, result.range.length > 0 { results.append(result) }
            if Date() > deadline { complete = false; stop.pointee = true }
        }
        return (results, complete)
    }

    /// The text a match is replaced with: as typed, or with $1, \n and \t in a regular expression.
    func replacement(for match: NSTextCheckingResult, in string: String, template: String) -> String {
        guard regex, let expression = try? expression() else { return template }
        var unescaped = ""
        var rest = template[...]
        while let c = rest.popFirst() {
            guard c == "\\", let next = rest.popFirst() else { unescaped.append(c); continue }
            switch next {
            case "n": unescaped.append("\n")
            case "t": unescaped.append("\t")
            default: unescaped.append("\\"); unescaped.append(next)
            }
        }
        return expression.replacementString(for: match, in: string, offset: 0, template: unescaped)
    }
}

/// The find bar of the open note: what is looked for, the matches, and replacing them.
@MainActor @Observable
final class FindModel {
    private(set) var isVisible = false
    var showsReplace = false
    var text = "" { didSet { if text != oldValue { patternChanged() } } }
    var replacement = ""
    var caseSensitive = UserDefaults.standard.bool(forKey: "findCaseSensitive") {
        didSet { UserDefaults.standard.set(caseSensitive, forKey: "findCaseSensitive"); patternChanged() }
    }
    var wholeWord = UserDefaults.standard.bool(forKey: "findWholeWord") {
        didSet { UserDefaults.standard.set(wholeWord, forKey: "findWholeWord"); patternChanged() }
    }
    var regex = UserDefaults.standard.bool(forKey: "findRegex") {
        didSet { UserDefaults.standard.set(regex, forKey: "findRegex"); patternChanged() }
    }

    private(set) var ranges: [NSRange] = []
    private(set) var current = 0
    private(set) var isInvalid = false
    private(set) var isIncomplete = false

    @ObservationIgnored private var results: [NSTextCheckingResult] = []
    /// Where looking starts: the caret when the bar was opened, or the last match gone to.
    @ObservationIgnored private var anchor = 0
    /// The caret was put somewhere by hand since then, so the next step starts from there.
    @ObservationIgnored private var caretMoved = false
    @ObservationIgnored private let editor: EditorBridge

    init(editor: EditorBridge) { self.editor = editor }

    private var pattern: FindPattern {
        FindPattern(text: text, caseSensitive: caseSensitive, wholeWord: wholeWord, regex: regex)
    }

    /// The matches the editor should show.
    var isHighlighting: Bool { isVisible && !text.isEmpty }

    var countText: String {
        if text.isEmpty { return "" }
        if isInvalid { return "Invalid pattern" }
        if ranges.isEmpty { return isIncomplete ? "Too slow" : "No matches" }
        return "\(current + 1) of \(ranges.count)\(isIncomplete ? "+" : "")"
    }

    // MARK: Showing

    /// Opens the bar, looking for the selected text if there is any (within one line). With the
    /// cursor in the bar itself, what was typed there stays.
    func show(replace: Bool) {
        if replace { showsReplace = true } else if !isVisible { showsReplace = false }
        if !editor.isInFindBar { useSelection() }
        isVisible = true
        caretMoved = false
        search()
        revealCurrent()
        editor.focusFindField()
    }

    /// Looks for the selected text from now on (also for ⌘G without the bar).
    func useSelection() {
        guard let textView = editor.textView else { return }
        let selection = textView.selectedRange()
        anchor = selection.location
        let selected = (textView.string as NSString).substring(with: selection)
        guard !selected.isEmpty, !selected.contains(where: \.isNewline) else { return }
        text = regex ? NSRegularExpression.escapedPattern(for: selected) : selected
    }

    /// Closes the bar; the current match stays selected in the text.
    func close() {
        guard isVisible else { return }
        let match = ranges.indices.contains(current) && !caretMoved ? ranges[current] : nil
        isVisible = false
        if let match { editor.textView?.setSelectedRange(match) }
        editor.focus()
    }

    /// Locking forgets what was looked for.
    func reset() {
        isVisible = false
        text = ""
        replacement = ""
        noteChanged()
    }

    // MARK: Searching

    private func patternChanged() {
        guard isVisible else { return }
        caretMoved = false
        search()
        revealCurrent()
    }

    /// Another note was opened.
    func noteChanged() {
        anchor = 0
        caretMoved = false
        current = 0
        if isVisible { search() } else { results = []; ranges = [] }
    }

    /// The text of the note was edited.
    func bodyChanged() {
        if isVisible { search(keepCurrent: !caretMoved) }
    }

    func caretMoved(to location: Int) {
        anchor = location
        caretMoved = true
    }

    private func search(keepCurrent: Bool = false) {
        isInvalid = false
        isIncomplete = false
        do {
            let found = try pattern.matches(in: editor.textView?.string ?? "")
            results = found.results
            isIncomplete = !found.complete
        } catch {
            results = []
            isInvalid = true
        }
        ranges = results.map(\.range)
        if keepCurrent {
            current = min(current, max(0, ranges.count - 1))
        } else {
            current = ranges.firstIndex { $0.location >= anchor } ?? 0
        }
    }

    /// The next (1) or previous (-1) match, around the end of the note.
    func step(_ direction: Int) {
        guard !text.isEmpty else { return }
        if !isVisible, let selection = editor.textView?.selectedRange() {
            anchor = selection.location
            search()
            caretMoved = !(ranges.indices.contains(current) && ranges[current] == selection)
        }
        guard !ranges.isEmpty else { NSSound.beep(); return }
        if caretMoved {
            current = direction > 0 ? ranges.firstIndex { $0.location >= anchor } ?? 0
                : ranges.lastIndex { $0.location < anchor } ?? ranges.count - 1
        } else {
            current = (current + direction + ranges.count) % ranges.count
        }
        go(to: ranges[current])
    }

    private func revealCurrent() {
        guard ranges.indices.contains(current) else { return }
        editor.textView?.scrollRangeToVisible(ranges[current])
    }

    private func go(to range: NSRange) {
        guard let textView = editor.textView else { return }
        // With the bar open the match is highlighted; without it, it is selected.
        textView.setSelectedRange(isVisible ? NSRange(location: range.location, length: 0) : range)
        textView.scrollRangeToVisible(range)
        anchor = range.location
        caretMoved = false
    }

    // MARK: Replacing

    var canReplace: Bool { !ranges.isEmpty && editor.textView?.isEditable == true }

    /// Replaces the current match and goes to the next one.
    func replaceCurrent() {
        guard canReplace, let textView = editor.textView, results.indices.contains(current) else { return }
        let match = results[current]
        let new = pattern.replacement(for: match, in: textView.string, template: replacement)
        insert(new, at: match.range, name: "Replace")
        anchor = match.range.location + (new as NSString).length
        caretMoved = false
        search()
        if !ranges.isEmpty { go(to: ranges[current]) }
    }

    /// Replaces every match as one step for Undo.
    func replaceAll() {
        guard canReplace, !isIncomplete, let textView = editor.textView,
              let first = results.first?.range else { return }
        let string = textView.string
        let text = string as NSString
        let pattern = pattern
        var new = ""
        var position = first.location
        for match in results {
            new += text.substring(with: NSRange(location: position, length: match.range.location - position))
            new += pattern.replacement(for: match, in: string, template: replacement)
            position = match.range.location + match.range.length
        }
        insert(new, at: NSRange(location: first.location, length: position - first.location), name: "Replace All")
        textView.setSelectedRange(NSRange(location: first.location, length: 0))
        anchor = first.location
        caretMoved = false
        search()
    }

    private func insert(_ new: String, at range: NSRange, name: String) {
        guard let textView = editor.textView else { return }
        textView.breakUndoCoalescing()
        textView.insertText(new, replacementRange: range)
        textView.breakUndoCoalescing()
        textView.undoManager?.setActionName(name)
        editor.undoReachesNote = true
    }
}
