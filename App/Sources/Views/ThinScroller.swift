import AppKit
import SwiftUI

/// A slim scroll bar: a thin rounded knob and no track, also when System Settings shows
/// scroll bars always (legacy style), like Sublime's.
final class ThinScroller: NSScroller {
    static let width: CGFloat = 10
    private static let knobWidth: CGFloat = 6

    override class func scrollerWidth(for controlSize: NSControl.ControlSize, scrollerStyle: NSScroller.Style) -> CGFloat {
        width
    }

    override class var isCompatibleWithOverlayScrollers: Bool { true }

    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}

    override func draw(_ dirtyRect: NSRect) {
        // No track background: only the knob.
        drawKnob()
    }

    override func drawKnob() {
        var knob = rect(for: .knob)
        guard knob.height > 0 else { return }
        knob.origin.x += (knob.width - Self.knobWidth) / 2
        knob.size.width = Self.knobWidth
        knob = knob.insetBy(dx: 0, dy: 2)
        let alpha: CGFloat = isHighlighted ? 0.55 : 0.4
        NSColor.labelColor.withAlphaComponent(alpha).setFill()
        NSBezierPath(roundedRect: knob, xRadius: Self.knobWidth / 2, yRadius: Self.knobWidth / 2).fill()
    }

    /// Gives `scrollView` a thin vertical scroller.
    static func install(in scrollView: NSScrollView) {
        guard !(scrollView.verticalScroller is ThinScroller) else { return }
        scrollView.verticalScroller = ThinScroller()
        scrollView.tile()
    }
}

/// Put in the background of a SwiftUI ScrollView: gives the scroll view around it a thin scroller.
struct ThinScrollerInstaller: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Finder() }
    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { (nsView as? Finder)?.install() }
    }

    final class Finder: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in self?.install() }
        }
        func install() {
            if let scrollView = enclosingScrollView { ThinScroller.install(in: scrollView) }
        }
    }
}
