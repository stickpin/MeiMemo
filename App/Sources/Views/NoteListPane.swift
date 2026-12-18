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

            if !model.tags.isEmpty {
                ChipFlow(spacing: 6) {
                    ForEach(model.tags) { tag in
                        TagChip(tag: tag, isOn: model.tagFilter.contains(tag.id)) { model.toggleTagFilter(tag) }
                    }
                }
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
    }
}

struct TagChip: View {
    let tag: Tag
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
                        NoteRow(item: item, tag: model.tag(id: item.note.tagID), query: model.query,
                                isSelected: item.id == model.current?.id)
                            .id(item.id)
                            .contentShape(Rectangle())
                            .onTapGesture { model.open(item.id) }
                            .contextMenu { RowMenu(model: model, item: item) }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 8)
                .background(ThinScrollerInstaller())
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
        let id = item.id
        Button(item.note.isPinned ? "Unpin" : "Pin") { model.togglePin(id) }
        Menu("Tag") {
            ForEach(model.tags) { tag in
                Button(tag.name) { model.setTag(tag, for: id) }
            }
            Divider()
            Button("No Tag") { model.setTag(nil, for: id) }
        }
        Divider()
        Button(item.note.isArchived ? "Move Out of Archive" : "Archive") { model.toggleArchive(id) }
        Button("Delete…") { model.delete(id) }
    }
}

/// Lays chips out in rows, wrapping when the list is narrow.
struct ChipFlow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(width: bounds.width, subviews: subviews) {
            for (index, x) in row.items {
                subviews[index].place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + row.y), proposal: .unspecified)
            }
        }
    }

    private struct Row { var items: [(Int, CGFloat)] = []; var y: CGFloat = 0; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows = [Row()]
        for (i, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            if rows[rows.count - 1].width > 0, rows[rows.count - 1].width + spacing + size.width > width {
                let last = rows[rows.count - 1]
                rows.append(Row(y: last.y + last.height + spacing))
            }
            let x = rows[rows.count - 1].width == 0 ? 0 : rows[rows.count - 1].width + spacing
            rows[rows.count - 1].items.append((i, x))
            rows[rows.count - 1].width = x + size.width
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
        }
        return rows
    }
}

struct NoteRow: View {
    let item: NoteListItem
    let tag: Tag?
    let query: SearchQuery?
    let isSelected: Bool

    var body: some View {
        let note = item.note
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                if let tag {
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
