import AppKit
import SwiftUI

/// The note editor: an NSTextView (TextKit 2) in a scroll view, with the line-number gutter.
/// Plain text, undo (kept per note), and the matches of the search or the
/// find bar drawn as temporary highlights that never touch the text or the undo history.
struct EditorView: NSViewRepresentable {
    let model: AppModel
    let noteID: UUID?
    /// Changes when the open note was replaced from outside (sync): reload its text.
    let revision: Int
    let font: NSFont
    let matches: [NSRange]
    let currentMatch: Int

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> EditorContainer {
        let container = EditorContainer()
        let textView = container.textView
        textView.delegate = context.coordinator
        context.coordinator.container = container
        model.editor.textView = textView
        return container
    }

    func updateNSView(_ container: EditorContainer, context: Context) {
        let c = context.coordinator
        c.model = model
        let textView = container.textView
        if c.font != font {
            c.font = font
            container.apply(font: font)
        }
        var reloaded = false
        if c.loadedID != noteID || c.revision != revision {
            let sameNote = c.loadedID == noteID
            let keepSelection = textView.selectedRange()
            c.loadedID = noteID
            c.revision = revision
            reloaded = true
            let body = noteID.flatMap { _ in model.current?.body } ?? ""
            c.isLoading = true
            textView.string = body
            textView.recomputeLineStarts()
            textView.isEditable = noteID != nil
            if sameNote {
                let length = (body as NSString).length
                textView.setSelectedRange(NSRange(location: min(keepSelection.location, length), length: 0))
            } else {
                textView.setSelectedRange(NSRange(location: 0, length: 0))
                textView.scroll(.zero)
            }
            c.isLoading = false
            container.textDidChange()
            // The find bar searches the editor's text, which is new now.
            let find = model.find
            DispatchQueue.main.async { sameNote ? find.bodyChanged() : find.noteChanged() }
        }
        if reloaded || c.matches != matches || c.currentMatch != currentMatch {
            c.matches = matches
            c.currentMatch = currentMatch
            container.highlight(matches, current: currentMatch)
            if reloaded, let first = matches.first {
                // Opening a note while searching: show the first match.
                DispatchQueue.main.async { textView.scrollRangeToVisible(first) }
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var model: AppModel
        weak var container: EditorContainer?
        var loadedID: UUID?
        var revision = 0
        var font: NSFont?
        var matches: [NSRange] = []
        var currentMatch = -1
        var isLoading = false
        private var undoManagers: [UUID: UndoManager] = [:]

        init(model: AppModel) { self.model = model }

        func textDidChange(_ notification: Notification) {
            guard !isLoading, let textView = container?.textView else { return }
            model.bodyDidChange(textView.string)
            model.cursor = textView.lineAndColumn()
            container?.textDidChange()
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let textView = container?.textView else { return }
            let position = textView.lineAndColumn()
            if model.cursor != position { model.cursor = position }
            container?.gutter.needsDisplay = true
            if !isLoading, textView.window?.firstResponder === textView {
                model.find.caretMoved(to: textView.selectedRange().location)
            }
        }

        /// Esc closes the find bar.
        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard model.find.isVisible, selector == #selector(NSResponder.cancelOperation(_:)) else { return false }
            model.find.close()
            return true
        }

        /// One undo history per note, so ⌘Z never reaches into another note.
        func undoManager(for view: NSTextView) -> UndoManager? {
            guard let id = loadedID else { return nil }
            if let manager = undoManagers[id] { return manager }
            let manager = UndoManager()
            undoManagers[id] = manager
            for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
                NotificationCenter.default.addObserver(self, selector: #selector(didUndoOrRedo(_:)), name: name, object: manager)
            }
            return manager
        }

        /// The text view does not always report a change made by undo, which left the old text in
        /// the saved note. So check after every undo and redo.
        @objc private func didUndoOrRedo(_ notification: Notification) {
            guard let textView = container?.textView, let id = loadedID, undoManagers[id] === notification.object as? UndoManager,
                  let body = model.current?.body, model.current?.id == id, textView.string != body else { return }
            textView.didChangeText()
        }
    }
}

/// Gutter + scroll view + text view.
final class EditorContainer: NSView {
    let scrollView = NSScrollView()
    let textView: MemoTextView
    let gutter = LineNumberGutter()

    override init(frame: NSRect) {
        textView = MemoTextView(usingTextLayoutManager: true)
        super.init(frame: frame)

        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.usesFontPanel = false
        textView.drawsBackground = true
        textView.backgroundColor = Theme.editorBackground
        textView.textColor = Theme.editorText
        textView.insertionPointColor = Theme.caret
        textView.selectedTextAttributes = [.backgroundColor: Theme.selection]
        textView.textContainerInset = NSSize(width: 4, height: 8)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.lineFragmentPadding = 6

        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        ThinScroller.install(in: scrollView)
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = Theme.editorBackground
        scrollView.borderType = .noBorder
        scrollView.contentView.postsBoundsChangedNotifications = true

        // macOS 14 no longer clips views to their bounds by default; the editor must not
        // paint over the header above it.
        clipsToBounds = true
        gutter.clipsToBounds = true
        gutter.textView = textView
        addSubview(gutter)
        addSubview(scrollView)

        NotificationCenter.default.addObserver(self, selector: #selector(viewDidScroll),
                                               name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
        NotificationCenter.default.addObserver(self, selector: #selector(viewDidScroll),
                                               name: NSView.frameDidChangeNotification, object: textView)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func viewDidScroll() { gutter.needsDisplay = true }

    override func layout() {
        super.layout()
        let w = gutter.preferredWidth
        gutter.frame = NSRect(x: 0, y: 0, width: w, height: bounds.height)
        scrollView.frame = NSRect(x: w, y: 0, width: max(0, bounds.width - w), height: bounds.height)
    }

    func apply(font: NSFont) {
        textView.font = font
        textView.typingAttributes = [.font: font, .foregroundColor: Theme.editorText]
        gutter.font = NSFont(name: font.fontName, size: max(8, font.pointSize - 1)) ?? font
        needsLayout = true
        gutter.needsDisplay = true
    }

    func textDidChange() {
        if gutter.frame.width != gutter.preferredWidth { needsLayout = true }
        gutter.needsDisplay = true
    }

    /// Search matches as rendering attributes: the current one solid, the others faint.
    func highlight(_ ranges: [NSRange], current: Int) {
        guard let tlm = textView.textLayoutManager, let cm = tlm.textContentManager else { return }
        let all = cm.documentRange
        tlm.removeRenderingAttribute(.backgroundColor, for: all)
        tlm.removeRenderingAttribute(.foregroundColor, for: all)
        let length = (textView.string as NSString).length
        for (i, r) in ranges.enumerated() where r.location + r.length <= length {
            guard let start = cm.location(all.location, offsetBy: r.location),
                  let end = cm.location(start, offsetBy: r.length),
                  let range = NSTextRange(location: start, end: end) else { continue }
            if i == current {
                tlm.addRenderingAttribute(.backgroundColor, value: Theme.matchCurrent, for: range)
                tlm.addRenderingAttribute(.foregroundColor, value: Theme.matchCurrentText, for: range)
            } else {
                tlm.addRenderingAttribute(.backgroundColor, value: Theme.matchOther, for: range)
            }
        }
        // TextKit 2 draws the lines in views of its own and does not redraw them for a changed
        // rendering attribute: without this, highlights stay (or stay away) until the next layout.
        func redraw(_ view: NSView) {
            view.needsDisplay = true
            view.subviews.forEach(redraw)
        }
        redraw(textView)
    }
}
