import SwiftUI

struct EditorPane: View {
    let model: AppModel
    @AppStorage(SettingsKey.fontName) private var fontName = EditorFont.defaultName
    @AppStorage(SettingsKey.fontSize) private var fontSize = EditorFont.defaultSize

    var body: some View {
        VStack(spacing: 0) {
            if let note = model.current {
                EditorHeader(model: model, note: note)
            }
            if model.current != nil, model.find.isVisible {
                FindBar(find: model.find, editor: model.editor)
            }
            EditorView(model: model, noteID: model.current?.id, revision: model.editorRevision,
                       font: EditorFont.font(name: fontName, size: fontSize),
                       matches: model.find.isHighlighting ? model.find.ranges : model.matchRanges,
                       currentMatch: model.find.isHighlighting ? model.find.current : model.currentMatch)
                .overlay {
                    if model.current == nil {
                        VStack(spacing: 8) {
                            Image(systemName: "note.text").font(.system(size: 34))
                            Text("No note open").font(.headline)
                            Text("Press ⌘N for a new note, or pick one on the right.").font(.callout)
                        }
                        .foregroundStyle(Color(Theme.secondaryText))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(Theme.editorBackground))
                    }
                }
        }
        .background(Color(Theme.editorBackground))
    }
}

struct EditorHeader: View {
    let model: AppModel
    let note: Note

    var body: some View {
        HStack(spacing: 10) {
            if note.isPinned {
                Image(systemName: "pin.fill").foregroundStyle(Color(Theme.accent)).font(.system(size: 11))
            }
            Text(note.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color(Theme.primaryText))
                .lineLimit(1)
                .truncationMode(.tail)
            TagMenu(model: model, tag: model.tag(id: note.tagID))
            if note.isArchived {
                Text("Archived").font(.system(size: 11)).foregroundStyle(Color(Theme.secondaryText))
            }
            Spacer(minLength: 8)
            if model.query != nil {
                MatchNavigator(model: model)
            }
            TimelineView(.periodic(from: .now, by: 30)) { context in
                Text("Edited \(RelativeTime.text(note.updatedAt, now: context.date))")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(Theme.secondaryText))
                    .help(note.updatedAt.formatted(date: .complete, time: .standard))
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 36)
        .background(Color(Theme.editorBackground))
        .overlay(alignment: .bottom) { Rectangle().fill(Color(Theme.divider).opacity(0.6)).frame(height: 1) }
    }
}

struct TagMenu: View {
    let model: AppModel
    let tag: Tag?

    var body: some View {
        Menu {
            ForEach(model.tags) { t in
                Button {
                    model.setTag(t)
                } label: {
                    Text(t.name)
                }
            }
            Divider()
            Button("No Tag") { model.setTag(nil) }
            Divider()
            SettingsLink { Text("Edit Tags…") }
                .simultaneousGesture(TapGesture().onEnded { UserDefaults.standard.set("tags", forKey: "settingsTab") })
        } label: {
            HStack(spacing: 5) {
                Circle().fill(tag.map { Color(Theme.tagColor($0)) } ?? Color.clear)
                    .overlay(Circle().strokeBorder(Color(Theme.secondaryText), lineWidth: tag == nil ? 1 : 0))
                    .frame(width: 8, height: 8)
                Text(tag?.name ?? "Tag")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(Theme.secondaryText))
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Tag")
    }
}

struct MatchNavigator: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 4) {
            let count = model.matchRanges.count
            Text(count == 0 ? "No matches" : "\(model.currentMatch + 1) of \(count) \(count == 1 ? "match" : "matches")")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(Color(count == 0 ? Theme.secondaryText : Theme.matchLabel))
            Button { model.showMatch(offset: -1) } label: { Image(systemName: "chevron.up") }
                .help("Previous match (⇧⌘G)")
            Button { model.showMatch(offset: 1) } label: { Image(systemName: "chevron.down") }
                .help("Next match (⌘G)")
        }
        .buttonStyle(.borderless)
        .disabled(model.matchRanges.isEmpty)
    }
}

enum RelativeTime {
    static func text(_ date: Date, now: Date) -> String {
        if now.timeIntervalSince(date) < 60 { return "just now" }
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f.localizedString(for: date, relativeTo: now)
    }

    /// List time: today "14:32", this year "12 Dec", older "12 Dec 2024".
    static func short(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
        if cal.isDateInYesterday(date) { return "Yesterday" }
        if cal.isDate(date, equalTo: Date(), toGranularity: .year) {
            return date.formatted(.dateTime.day().month(.abbreviated))
        }
        return date.formatted(.dateTime.day().month(.abbreviated).year())
    }
}
