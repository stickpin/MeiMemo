import AppKit
import SwiftUI

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var name: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    @MainActor func apply() {
        switch self {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

enum SettingsKey {
    static let appearance = "appearance"
    static let fontName = "editorFontName"
    static let fontSize = "editorFontSize"
}

/// Editor font defaults: Sublime Text's Menlo 10.
enum EditorFont {
    static let defaultName = "Menlo"
    static let defaultSize: Double = 10
    static let sizes: ClosedRange<Double> = 8...36

    static func font(name: String, size: Double) -> NSFont {
        NSFont(name: name, size: size)
            ?? NSFont(name: defaultName, size: size)
            ?? .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    /// Fixed-pitch font families installed on this Mac.
    static var monospacedFamilies: [String] {
        let names = NSFontManager.shared.availableFontNames(with: .fixedPitchFontMask) ?? []
        var families = Set<String>()
        for name in names {
            if let family = NSFont(name: name, size: 12)?.familyName, !family.hasPrefix(".") { families.insert(family) }
        }
        return families.sorted()
    }

    /// The regular face of a family (the editor stores a PostScript name).
    static func regularFaceName(family: String) -> String {
        NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: 12)?.fontName ?? family
    }
}

struct SettingsView: View {
    @AppStorage(SettingsKey.appearance) private var appearance = AppAppearance.system
    @AppStorage(SettingsKey.fontName) private var fontName = EditorFont.defaultName
    @AppStorage(SettingsKey.fontSize) private var fontSize = EditorFont.defaultSize
    private let families = EditorFont.monospacedFamilies

    var body: some View {
        Form {
            Picker("Appearance:", selection: $appearance) {
                ForEach(AppAppearance.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.segmented)
            .onChange(of: appearance) { _, new in new.apply() }

            Picker("Editor font:", selection: Binding(
                get: { EditorFont.font(name: fontName, size: 12).familyName ?? fontName },
                set: { fontName = EditorFont.regularFaceName(family: $0) })) {
                ForEach(families, id: \.self) { Text($0).tag($0) }
            }

            LabeledContent("Font size:") {
                HStack {
                    TextField("", value: $fontSize, format: .number.precision(.fractionLength(0...1)))
                        .frame(width: 48)
                    Stepper("", value: $fontSize, in: EditorFont.sizes, step: 1).labelsHidden()
                    Button("Default (Menlo 10)") {
                        fontName = EditorFont.defaultName
                        fontSize = EditorFont.defaultSize
                    }
                }
            }

            Text("The quick brown fox jumps over the lazy dog 0123456789")
                .font(Font(EditorFont.font(name: fontName, size: fontSize)))
                .foregroundStyle(Color(Theme.editorText))
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(Theme.editorBackground), in: RoundedRectangle(cornerRadius: 6))
        }
        .padding(20)
        .frame(width: 460)
    }
}
