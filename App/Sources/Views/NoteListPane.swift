import SwiftUI

struct NoteListPane: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SearchField(model: model)
                .frame(height: 28)
                .padding(.top, 10)

            Picker("", selection: $model.section) {
                Text("All \(model.counts.all)").tag(NoteSection.all)
                Text("Pinned \(model.counts.pinned)").tag(NoteSection.pinned)
                Text("Archive \(model.counts.archive)").tag(NoteSection.archive)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)

            HStack(spacing: 6) {
                ForEach(NoteTag.allCases) { tag in
                    TagChip(tag: tag, isOn: model.tags.contains(tag)) { model.toggleTag(tag) }
                }
                Spacer()
            }

            Text(model.resultCountText)
                .font(.system(size: 11))
                .foregroundStyle(Color(Theme.secondaryText))
                .padding(.top, 2)

            NoteList(model: model)
                .padding(.horizontal, -10)
        }
        .padding(.horizontal, 10)
        .background(Color(Theme.listBackground))
        .overlay(alignment: .leading) { Rectangle().fill(Color(Theme.divider)).frame(width: 1) }
    }
}

struct TagChip: View {
    let tag: NoteTag
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Circle().fill(Color(Theme.tagColor(tag))).frame(width: 7, height: 7)
                Text(tag.name).font(.system(size: 11))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(Color(isOn ? Theme.primaryText : Theme.secondaryText))
            .background(Capsule().fill(isOn ? Color(Theme.tagColor(tag)).opacity(0.28) : Color.primary.opacity(0.06)))
            .overlay(Capsule().strokeBorder(isOn ? Color(Theme.tagColor(tag)) : .clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help(isOn ? "Stop filtering by \(tag.name)" : "Show only \(tag.name) notes")
    }
}

struct NoteList: View {
    let model: AppModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(model.items) { item in
                        NoteRow(item: item, query: model.query, isSelected: item.id == model.current?.id)
                            .id(item.id)
                            .contentShape(Rectangle())
                            .onTapGesture { model.open(item.id) }
                            .contextMenu { RowMenu(model: model, item: item) }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 8)
            }
            .onChange(of: model.current?.id) { _, id in
                guard let id else { return }
                proxy.scrollTo(id)
            }
        }
    }
}

struct RowMenu: View {
    let model: AppModel
    let item: NoteListItem

    var body: some View {
        Button(item.note.isPinned ? "Unpin" : "Pin") { model.open(item.id); model.togglePin() }
        Menu("Tag") {
            ForEach(NoteTag.allCases) { tag in
                Button(tag.name) { model.open(item.id); model.setTag(tag) }
            }
            Divider()
            Button("No Tag") { model.open(item.id); model.setTag(nil) }
        }
        Divider()
        Button(item.note.isArchived ? "Move Out of Archive" : "Archive") { model.open(item.id); model.toggleArchive() }
        if item.note.isArchived {
            Button("Delete Permanently…") { model.open(item.id); model.deletePermanently() }
        }
    }
}

struct NoteRow: View {
    let item: NoteListItem
    let query: SearchQuery?
    let isSelected: Bool

    var body: some View {
        let note = item.note
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                if let tag = note.tag {
                    Circle().fill(Color(Theme.tagColor(tag))).frame(width: 7, height: 7)
                }
                Text(highlighted(note.title, bold: true))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                if note.isPinned {
                    Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(Color(Theme.accent))
                }
                Text(RelativeTime.short(note.updatedAt))
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Color(Theme.secondaryText))
            }
            let snippet = query?.snippet(in: note.body) ?? note.preview
            Text(highlighted(snippet.isEmpty ? " " : snippet, bold: false))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6).fill(isSelected ? Color(Theme.selectedRow) : .clear))
    }

    private func highlighted(_ text: String, bold: Bool) -> AttributedString {
        var s = AttributedString(text)
        s.font = bold ? .system(size: 13, weight: .semibold) : .system(size: 12)
        s.foregroundColor = Color(bold ? Theme.primaryText : Theme.secondaryText)
        guard let query else { return s }
        for r in query.ranges(in: text) {
            guard let range = Range(r, in: text),
                  let lower = AttributedString.Index(range.lowerBound, within: s),
                  let upper = AttributedString.Index(range.upperBound, within: s) else { continue }
            s[lower..<upper].backgroundColor = Color(Theme.listMatch)
            s[lower..<upper].foregroundColor = Color(Theme.primaryText)
        }
        return s
    }
}
