import AppKit

/// The standard About window, as in the other Mei apps: "Version x.y" (no build number in
/// brackets) and a thank-you to the projects MeiMemo is built on, with links.
@MainActor
enum AboutPanel {
    static func credits() -> NSAttributedString {
        let center = NSMutableParagraphStyle()
        center.alignment = .center
        let base: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                                                   .paragraphStyle: center, .foregroundColor: NSColor.labelColor]
        let text = NSMutableAttributedString(
            string: "Temporary notes, searched all at once.\n\nThank you to GRDB, SQLCipher and SQLite, which MeiMemo is built on.\n\n",
            attributes: base)
        func link(_ title: String, _ url: URL?) {
            var attributes = base
            attributes[.link] = url
            text.append(NSAttributedString(string: title, attributes: attributes))
        }
        link("GRDB", URL(string: "https://github.com/groue/GRDB.swift"))
        text.append(NSAttributedString(string: "  ·  ", attributes: base))
        link("SQLCipher", URL(string: "https://www.zetetic.net/sqlcipher/"))
        text.append(NSAttributedString(string: "  ·  ", attributes: base))
        link("sqlite.org", URL(string: "https://sqlite.org"))
        return text
    }

    static func show() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        // An empty build version hides the "(…)" after the version.
        NSApp.orderFrontStandardAboutPanel(options: [.applicationIcon: AppIconStyle.shown,
                                                     .applicationVersion: version, .version: "",
                                                     .credits: credits()])
        NSApp.activate(ignoringOtherApps: true)
    }
}
