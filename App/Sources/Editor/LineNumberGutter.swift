import AppKit

/// Line numbers to the left of the editor, like Sublime's gutter. It is a sibling of the scroll
/// view (not an NSRulerView) and reads positions from the TextKit 2 layout fragments on screen.
final class LineNumberGutter: NSView {
    weak var textView: MemoTextView?
    var font: NSFont = .monospacedDigitSystemFont(ofSize: 10, weight: .regular) {
        didSet { invalidateIntrinsicContentSize(); needsDisplay = true }
    }

    override var isFlipped: Bool { true }

    /// Width that fits the largest line number (at least three digits) plus padding.
    var preferredWidth: CGFloat {
        let digits = max(3, String(textView?.lineStarts.count ?? 1).count)
        let w = NSAttributedString(string: String(repeating: "8", count: digits), attributes: [.font: font]).size().width
        return ceil(w) + 22
    }

    override func draw(_ dirtyRect: NSRect) {
        Theme.editorBackground.setFill()
        dirtyRect.fill()
        guard let textView, let tlm = textView.textLayoutManager,
              let contentManager = tlm.textContentManager else { return }

        let caretLine = textView.selectedRange().length == 0 ? textView.lineNumber(at: textView.selectedRange().location) : -1
        let normal: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: Theme.gutterText]
        let bright: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: Theme.gutterCurrentText]
        let origin = textView.textContainerOrigin
        let visible = textView.visibleRect
        let numberHeight = NSAttributedString(string: "8", attributes: normal).size().height

        func drawNumber(_ n: Int, lineTop: CGFloat, lineHeight: CGFloat) {
            let p = convert(NSPoint(x: 0, y: lineTop + origin.y), from: textView)
            if n == caretLine, let band = textView.currentLineRect() {
                let bandTop = convert(NSPoint(x: 0, y: band.minY), from: textView).y
                Theme.currentLine.setFill()
                NSRect(x: 0, y: bandTop, width: bounds.width, height: band.height).fill()
            }
            let s = NSAttributedString(string: "\(n)", attributes: n == caretLine ? bright : normal)
            let size = s.size()
            s.draw(at: NSPoint(x: bounds.width - 10 - size.width, y: p.y + max(0, (lineHeight - numberHeight) / 2)))
        }

        let docStart = contentManager.documentRange.location
        if textView.string.isEmpty {
            let f = textView.font ?? font
            drawNumber(1, lineTop: 0, lineHeight: ceil(f.ascender - f.descender + f.leading))
            return
        }
        let start = tlm.textViewportLayoutController.viewportRange?.location ?? docStart
        let endsWithNewline = textView.string.hasSuffix("\n")
        let docEnd = contentManager.documentRange.endLocation
        tlm.enumerateTextLayoutFragments(from: start, options: [.ensuresLayout]) { fragment in
            let frame = fragment.layoutFragmentFrame
            if frame.minY > visible.maxY { return false }
            let offset = contentManager.offset(from: docStart, to: fragment.rangeInElement.location)
            let first = fragment.textLineFragments.first
            let lineHeight = first?.typographicBounds.height ?? frame.height
            drawNumber(textView.lineNumber(at: offset), lineTop: frame.minY + (first?.typographicBounds.minY ?? 0),
                       lineHeight: lineHeight)
            // The empty line after a final newline.
            if endsWithNewline, fragment.rangeInElement.endLocation.compare(docEnd) != .orderedAscending {
                let lines = fragment.textLineFragments
                let extraTop: CGFloat
                if lines.count > 1, let last = lines.last, last.characterRange.length == 0 {
                    extraTop = frame.minY + last.typographicBounds.minY
                } else {
                    extraTop = frame.maxY
                }
                drawNumber(textView.lineStarts.count, lineTop: extraTop, lineHeight: lineHeight)
            }
            return true
        }
    }
}
