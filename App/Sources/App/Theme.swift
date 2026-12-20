import AppKit
import SwiftUI

/// Colours for both appearances. Dark is Sublime Text's Mariana; light is a plain light palette.
/// Every colour is dynamic, so it follows the window's appearance when it is drawn.
enum Theme {
    private static func dynamic(dark: UInt32, light: UInt32, darkAlpha: CGFloat = 1, lightAlpha: CGFloat = 1) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? hex(dark, darkAlpha) : hex(light, lightAlpha)
        }
    }

    static func hex(_ v: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                blue: CGFloat(v & 0xFF) / 255, alpha: alpha)
    }

    // Editor
    static let editorBackground = dynamic(dark: 0x303841, light: 0xFFFFFF)
    static let editorText = dynamic(dark: 0xD8DEE9, light: 0x1D1D1F)
    static let gutterText = dynamic(dark: 0x848B95, light: 0xA1A1A6)
    static let gutterCurrentText = dynamic(dark: 0xD8DEE9, light: 0x1D1D1F)
    static let currentLine = dynamic(dark: 0x3B444F, light: 0xF2F4F7)
    static let selection = dynamic(dark: 0x4E5A65, light: 0xC8DDF9)
    static let caret = dynamic(dark: 0xF9AE58, light: 0x1D1D1F)
    static let matchCurrent = dynamic(dark: 0xF9AE58, light: 0xFFC93C)
    static let matchCurrentText = dynamic(dark: 0x1B1F24, light: 0x1D1D1F)
    static let matchLabel = dynamic(dark: 0xF9AE58, light: 0xB86E00)
    static let matchOther = dynamic(dark: 0xF9AE58, light: 0xFFE08A, darkAlpha: 0.32, lightAlpha: 1)

    // Chrome
    static let listBackground = dynamic(dark: 0x282E35, light: 0xF5F5F7)
    static let titleBar = dynamic(dark: 0x262A30, light: 0xECECEE)
    static let statusBar = dynamic(dark: 0x262A30, light: 0xECECEE)
    static let divider = dynamic(dark: 0x1B1F24, light: 0xD8D8DC)
    static let selectedRow = dynamic(dark: 0x3D5A7A, light: 0xD6E6FB)
    static let accent = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? hex(0x6699CC) : .systemBlue
    }
    static let primaryText = dynamic(dark: 0xD8DEE9, light: 0x1D1D1F)
    static let secondaryText = dynamic(dark: 0x8B939E, light: 0x6E6E73)
    static let fieldBackground = dynamic(dark: 0x1F2429, light: 0xFFFFFF)
    static let fieldBorder = dynamic(dark: 0x424C57, light: 0xC9C9CE)
    static let barButton = dynamic(dark: 0x3B444F, light: 0xE2E2E7)
    static let listMatch = dynamic(dark: 0xF9AE58, light: 0xFFE08A, darkAlpha: 0.45, lightAlpha: 1)

    static func tagColor(_ tag: Tag) -> NSColor { color(hex: tag.color) }

    /// "#RRGGBB" → colour (grey if it cannot be read).
    static func color(hex: String) -> NSColor {
        let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard digits.count == 6, let v = UInt32(digits, radix: 16) else { return .systemGray }
        return Self.hex(v)
    }

    static func hexString(_ color: NSColor) -> String {
        guard let c = color.usingColorSpace(.sRGB) else { return "#888888" }
        return String(format: "#%02X%02X%02X", Int((c.redComponent * 255).rounded()),
                      Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
    }
}

extension Color {
    init(_ ns: NSColor) { self.init(nsColor: ns) }
}
