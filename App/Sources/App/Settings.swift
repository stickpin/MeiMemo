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

/// Which app icon the Dock and the About window show. While MeiMemo is closed, the Dock tile
/// plug-in (DockTile/) shows the same one in the Dock; Finder shows the icon macOS chooses.
enum AppIconStyle: String, CaseIterable, Identifiable {
    case automatic, light, dark
    var id: String { rawValue }
    var name: String {
        switch self {
        case .automatic: "Automatic"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    @MainActor func apply() {
        switch self {
        case .automatic: NSApp.applicationIconImage = nil
        case .light: NSApp.applicationIconImage = NSImage(named: "AppIconLight")
        case .dark: NSApp.applicationIconImage = NSImage(named: "AppIconDark")
        }
        // The Dock tile plug-in draws the closed app's Dock icon from the same setting.
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name("app.meimemo.MeiMemo.appIconChanged"), object: nil, deliverImmediately: true)
    }

    @MainActor static var saved: AppIconStyle {
        AppIconStyle(rawValue: UserDefaults.standard.string(forKey: SettingsKey.appIcon) ?? "") ?? .automatic
    }

    @MainActor static func applySaved() { saved.apply() }

    /// The icon MeiMemo shows in its own windows (About, lock screen). With Automatic it matches
    /// MeiMemo's appearance: the icon macOS hands to the app itself is always the light one.
    @MainActor static var shown: NSImage {
        let dark = switch saved {
        case .automatic: NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        case .light: false
        case .dark: true
        }
        return NSImage(named: dark ? "AppIconDark" : "AppIconLight") ?? NSApp.applicationIconImage
    }
}

enum SettingsKey {
    static let appIcon = "appIcon"
    static let appearance = "appearance"
    static let fontName = "editorFontName"
    static let fontSize = "editorFontSize"
    static let tab = "settingsTab"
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
    let model: AppModel
    @AppStorage(SettingsKey.tab) private var tab = "general"

    var body: some View {
        TabView(selection: $tab) {
            GeneralSettings()
                .settingsPage()
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag("general")
            // The stacks keep the tab's root view the same when the notes lock: if the root itself
            // is swapped, SwiftUI drops the tab's icon and name.
            VStack(spacing: 0) { TagsSettings(model: model) }
                .settingsPage()
                .tabItem { Label("Tags", systemImage: "tag") }
                .tag("tags")
            VStack(spacing: 0) { SecuritySettings(model: model) }
                .settingsPage()
                .tabItem { Label("Password", systemImage: "lock") }
                .tag("security")
            SyncSettings(model: model)
                .settingsPage()
                .tabItem { Label("Sync", systemImage: "icloud") }
                .tag("sync")
        }
    }
}

extension View {
    /// Each Settings tab is as tall as its content, so nothing scrolls.
    func settingsPage() -> some View {
        frame(width: 540)
            .fixedSize(horizontal: false, vertical: true)
            .scrollDisabled(true)
    }
}

// MARK: General

struct GeneralSettings: View {
    @AppStorage(SettingsKey.appearance) private var appearance = AppAppearance.system
    @AppStorage(SettingsKey.appIcon) private var appIcon = AppIconStyle.automatic
    @AppStorage(Updater.automaticKey) private var checkForUpdates = true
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

            Picker("App icon:", selection: $appIcon) {
                ForEach(AppIconStyle.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.segmented)
            .onChange(of: appIcon) { _, new in new.apply() }

            LabeledContent("Updates:") {
                HStack {
                    Toggle("Check automatically", isOn: $checkForUpdates)
                    Spacer()
                    Button("Check Now") { Updater.shared.check() }
                }
            }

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
        .formStyle(.grouped)
    }
}

// MARK: Tags

struct TagsSettings: View {
    let model: AppModel
    @State private var tags: [Tag] = []
    @State private var selection: Tag.ID?

    var body: some View {
        if model.isLocked {
            LockedNotice()
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text("Tags group your notes. Filter by them with the chips above the list.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                List(selection: $selection) {
                    ForEach($tags) { $tag in
                        HStack(spacing: 10) {
                            ColorPicker("", selection: Binding(
                                get: { Color(Theme.color(hex: tag.color)) },
                                set: { tag.color = Theme.hexString(NSColor($0)); save() }),
                                        supportsOpacity: false)
                                .labelsHidden()
                                .frame(width: 44)
                            TextField("Name", text: $tag.name)
                                .textFieldStyle(.plain)
                                .onSubmit(save)
                            Spacer()
                            Button {
                                remove(tag)
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless)
                            .help("Delete this tag (notes keep their text, they just lose the tag)")
                        }
                        .tag(tag.id)
                    }
                    .onMove { from, to in
                        tags.move(fromOffsets: from, toOffset: to)
                        save()
                    }
                }
                .frame(height: CGFloat(max(tags.count, 1)) * 32 + 20)
                HStack {
                    Button {
                        let color = Tag.palette.first { c in !tags.contains { $0.color == c } } ?? Tag.palette[0]
                        tags.append(Tag(id: Tag.newID(), name: "New Tag", color: color, sortOrder: tags.count))
                        save()
                        selection = tags.last?.id
                    } label: {
                        Label("Add Tag", systemImage: "plus")
                    }
                    Spacer()
                    Text("Drag to reorder.").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(20)
            .onAppear { tags = model.tags }
            .onDisappear(perform: save)
            .onChange(of: tags.map(\.name)) { _, _ in save() }
        }
    }

    private func remove(_ tag: Tag) {
        tags.removeAll { $0.id == tag.id }
        save()
    }

    private func save() {
        let cleaned = tags.map { t -> Tag in
            var t = t
            t.name = t.name.trimmingCharacters(in: .whitespaces)
            if t.name.isEmpty { t.name = "Untitled" }
            return t
        }
        guard cleaned != model.tags else { return }
        model.saveTags(cleaned)
    }
}

struct LockedNotice: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "lock.fill").font(.largeTitle).foregroundStyle(.secondary)
            Text("Unlock MeiMemo to change this.")
        }
        .frame(maxWidth: .infinity, minHeight: 200)
        .padding(20)
    }
}

// MARK: Password

struct SecuritySettings: View {
    let model: AppModel
    @AppStorage(LockController.Defaults.touchID) private var touchID = false
    @AppStorage(LockController.Defaults.autoLock) private var autoLock = 15
    @AppStorage(LockController.Defaults.lockOnSleep) private var lockOnSleep = true
    @State private var current = ""
    @State private var new = ""
    @State private var confirm = ""
    @State private var message: String?
    @State private var isError = false
    @State private var busy = false

    var body: some View {
        if model.isLocked {
            LockedNotice()
        } else {
            Form {
                if model.lock.hasPassword {
                    Section {
                        Toggle("Unlock with Touch ID", isOn: Binding(get: { touchID },
                                                                     set: { model.lock.setTouchID($0); touchID = $0 }))
                            .disabled(!LockController.biometryAvailable)
                        Picker("Lock after:", selection: $autoLock) {
                            Text("1 minute idle").tag(1)
                            Text("5 minutes idle").tag(5)
                            Text("15 minutes idle").tag(15)
                            Text("1 hour idle").tag(60)
                            Text("Never").tag(0)
                        }
                        Toggle("Lock when the Mac sleeps or the screen locks", isOn: $lockOnSleep)
                        Text("Lock now with ⌃⌘L or the lock in the title bar.")
                            .font(.caption).foregroundStyle(.secondary)
                    } header: {
                        Text("Your notes are encrypted with a password.")
                    }
                    Section("Change or turn off the password") {
                        LabeledContent("Current password:") { PasswordField(placeholder: "Current password", text: $current).frame(width: 240) }
                        LabeledContent("New password:") { PasswordField(placeholder: "New password", text: $new).frame(width: 240) }
                        LabeledContent("Repeat new password:") { PasswordField(placeholder: "Repeat", text: $confirm).frame(width: 240) }
                        HStack {
                            Button("Change Password") {
                                run(needsCurrent: true, needsNew: true) { try model.setPassword(new, current: current) }
                            }
                            .disabled(busy)
                            Spacer()
                            Button("Turn Off Password…", role: .destructive) {
                                run(needsCurrent: true, needsNew: false) { try model.removePassword(current) }
                            }
                            .disabled(busy)
                        }
                    }
                } else {
                    Section {
                        Text("With a password, the notes database on this Mac and the notes in iCloud are encrypted (AES-256). MeiMemo asks for it when it starts and after it locks. Unlocking with Touch ID can be turned on afterwards.")
                            .font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        LabeledContent("Password:") { PasswordField(placeholder: "Password", text: $new).frame(width: 240) }
                        LabeledContent("Repeat password:") { PasswordField(placeholder: "Repeat", text: $confirm, onSubmit: setFirst).frame(width: 240) }
                        Text("If you forget the password, the notes cannot be recovered.")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("Set Password") {
                            setFirst()
                        }
                        .keyboardShortcut(.defaultAction)
                        .disabled(busy)
                    } header: {
                        Text("Protect your notes with a password")
                    }
                }
                if let message {
                    Text(message).foregroundStyle(isError ? .red : .green)
                }
            }
            .formStyle(.grouped)
        }
    }

    private func setFirst() {
        run(needsCurrent: false, needsNew: true) { try model.setPassword(new, current: nil) }
    }

    /// Checks the fields (after every field has passed on its text), then runs the action.
    private func run(needsCurrent: Bool, needsNew: Bool, _ action: @escaping @MainActor () throws -> Void) {
        commitFieldsThen {
            if needsCurrent, current.isEmpty { return fail("Enter the current password.") }
            if needsNew {
                if new.isEmpty { return fail("Enter a password.") }
                if new != confirm { return fail("The two passwords are not the same.") }
            }
            busy = true
            defer { busy = false }
            do {
                try action()
                message = "Done."
                isError = false
                current = ""; new = ""; confirm = ""
            } catch {
                fail(error.localizedDescription)
            }
        }
    }

    private func fail(_ text: String) {
        message = text
        isError = true
    }
}

// MARK: Sync

struct SyncSettings: View {
    let model: AppModel
    @AppStorage(SyncEngine.enabledKey) private var enabled = false
    @AppStorage(SyncEngine.markerDaysKey) private var markerDays = 30
    @State private var password = ""
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                Toggle("Sync notes through iCloud Drive", isOn: Binding(get: { enabled },
                                                                        set: { model.setSyncEnabled($0); enabled = $0 }))
                    .disabled(model.isLocked || !SyncEngine.iCloudDriveAvailable)
                Text("Notes are kept in iCloud Drive › MeiMemo, one small file per note, and merged on each Mac: the most recent change of a note wins. If your notes have a password, the files are encrypted with it.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !SyncEngine.iCloudDriveAvailable {
                    Text("iCloud Drive is off. Turn it on in System Settings › Apple Account › iCloud.")
                        .foregroundStyle(.orange)
                }
            }
            if enabled {
                Section {
                    LabeledContent("Status:") { Text(statusDetail) }
                    Picker("Remove deletion markers after:", selection: $markerDays) {
                        ForEach(SyncEngine.markerDayChoices, id: \.self) { days in
                            Text(days == 0 ? "Never" : "\(days) days").tag(days)
                        }
                    }
                    Text("A deleted note leaves a tiny marker in iCloud so your other Macs delete it too. A Mac that hasn't synced for longer than this could bring the note back.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("Sync Now") { model.sync.run(model) }
                            .disabled(model.isLocked)
                        Button("Show in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([SyncEngine.folder])
                        }
                    }
                }
                if model.sync.status == .needsPassword {
                    Section("The notes in iCloud have a password") {
                        Text("They were protected on another Mac. Enter that password to sync this Mac. "
                             + (model.lock.hasPassword ? "It replaces this Mac's password." : "This Mac's notes stay without a password unless you set one."))
                            .font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        LabeledContent("Password:") { PasswordField(placeholder: "Password from your other Mac", text: $password).frame(width: 240) }
                        Button("Join") { commitFieldsThen {
                            do {
                                try model.joinProtectedSync(password: password)
                                password = ""
                                error = nil
                            } catch {
                                self.error = error.localizedDescription
                            }
                        } }
                        if let error { Text(error).foregroundStyle(.red) }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var statusDetail: String {
        switch model.sync.status {
        case .off: "Off"
        case .syncing: "Syncing…"
        case .idle(let date): date.map { "Synced at \($0.formatted(date: .omitted, time: .standard))" } ?? "Waiting"
        case .needsPassword: "Password needed"
        case .unavailable(let why), .failed(let why): why
        }
    }
}
