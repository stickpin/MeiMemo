import AppKit
import SwiftUI

/// Remembers the main window's size, position and screen between launches.
///
/// The frame is kept in global screen coordinates, which also tell which screen it was on.
/// SwiftUI's own frame saving ("NSWindow Frame main") is removed at every launch: it also
/// stores macOS tiling, which put the window back tiled on the main screen instead of where
/// it was left.
struct WindowFrameKeeper: NSViewRepresentable {
    static let testRun = UserDefaults.standard.string(forKey: "databasePath") != nil
    /// Test databases keep their own frame, so a test run never moves the real window.
    static let key = testRun ? "testWindowFrame" : "windowFrame"
    static let swiftUIKey = "NSWindow Frame main"

    /// Call before the window exists.
    static func prepare() {
        let defaults = UserDefaults.standard
        guard !testRun, let old = defaults.string(forKey: swiftUIKey) else { return }
        if defaults.string(forKey: key) == nil, let rect = untiledFrame(in: old) {
            defaults.set(NSStringFromRect(rect), forKey: key)
        }
        defaults.removeObject(forKey: swiftUIKey)
    }

    /// The window's own frame from a saved AppKit frame string (the untiled one if it was tiled).
    private static func untiledFrame(in saved: String) -> NSRect? {
        if let start = saved.range(of: "\"untiledFrame\":\"")?.upperBound,
           let end = saved[start...].firstIndex(of: "\"") {
            let rect = NSRectFromString(String(saved[start..<end]))
            if rect.width > 100 { return rect }
        }
        let numbers = saved.split(separator: " ").prefix(4).compactMap { Double($0) }
        guard numbers.count == 4, numbers[2] > 100 else { return nil }
        return NSRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
    }

    func makeNSView(context: Context) -> NSView { KeeperView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class KeeperView: NSView {
        private var restored = false
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, observers.isEmpty else { return }
            window.isRestorable = false
            let saved = UserDefaults.standard.string(forKey: WindowFrameKeeper.key).map(NSRectFromString)
            // SwiftUI sizes the window as it appears; put it back after that, then once more in
            // case SwiftUI moved it again.
            for delay in [0.0, 0.3] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak window] in
                    guard let self, let window else { return }
                    // Stop SwiftUI's own saving, which test runs would share with the real window.
                    window.setFrameAutosaveName("")
                    if let saved { Self.place(window, at: saved) }
                    self.restored = true
                }
            }
            for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification, NSWindow.willCloseNotification] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self, weak window] _ in
                    MainActor.assumeIsolated {
                        guard let self, self.restored, let window else { return }
                        UserDefaults.standard.set(NSStringFromRect(window.frame), forKey: WindowFrameKeeper.key)
                    }
                })
            }
        }

        /// Puts the window at `frame` if that is still on a screen; otherwise keeps its size and
        /// centres it on the main screen (for example after a monitor was unplugged).
        private static func place(_ window: NSWindow, at frame: NSRect) {
            let onScreen = NSScreen.screens.contains { screen in
                let shared = screen.visibleFrame.intersection(frame)
                return shared.width >= 200 && shared.height >= 100
            }
            if onScreen {
                window.setFrame(frame, display: true)
            } else if let screen = NSScreen.main {
                let visible = screen.visibleFrame
                let size = NSSize(width: min(frame.width, visible.width), height: min(frame.height, visible.height))
                window.setFrame(NSRect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2,
                                       width: size.width, height: size.height), display: true)
            }
        }
    }
}
