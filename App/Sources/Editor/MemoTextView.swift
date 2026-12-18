import AppKit

/// The plain-text editor (TextKit 2). It draws the current-line band and keeps a table of
/// line starts for the gutter and the status bar.
final class MemoTextView: NSTextView {
    /// UTF-16 offsets where each line starts; always begins with 0.
    private(set) var lineStarts: [Int] = [0]

    func recomputeLineStarts() {
        var starts = [0]
        let units = string.utf16
        var i = 0
        for u in units {
            i += 1
            if u == 10 { starts.append(i) }
        }
        lineStarts = starts
    }

    /// 1-based line number of a UTF-16 offset.
    func lineNumber(at offset: Int) -> Int {
        var lo = 0, hi = lineStarts.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if lineStarts[mid] <= offset { lo = mid } else { hi = mid - 1 }
        }
        return lo + 1
    }

    func lineAndColumn() -> (line: Int, column: Int) {
        let offset = selectedRange().location
        let line = lineNumber(at: offset)
        let start = lineStarts[line - 1]
        let column = (string as NSString).substring(with: NSRange(location: start, length: offset - start)).count + 1
        return (line, column)
    }

    /// The rectangle of the line holding the caret, across the whole width, in view coordinates.
    func currentLineRect() -> NSRect? {
        guard let tlm = textLayoutManager, selectedRange().length == 0,
              let location = tlm.textSelections.first?.textRanges.first?.location else { return nil }
        var found: CGRect?
        tlm.enumerateTextSegments(in: NSTextRange(location: location), type: .standard,
                                  options: [.rangeNotRequired]) { _, frame, _, _ in
            found = frame
            return false
        }
        guard let frame = found, frame.height > 0 else { return nil }
        return NSRect(x: 0, y: frame.minY + textContainerOrigin.y, width: bounds.width, height: frame.height)
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        if let line = currentLineRect(), line.intersects(rect) {
            Theme.currentLine.setFill()
            line.fill()
        }
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        needsDisplay = true
    }

    override func didChangeText() {
        recomputeLineStarts()
        super.didChangeText()
        needsDisplay = true
    }

    // Plain text only: paste without styles.
    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }
}
