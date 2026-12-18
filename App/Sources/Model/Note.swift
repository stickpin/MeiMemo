import Foundation

/// One note. The title is not stored: it is the first non-empty line of the body.
struct Note: Identifiable, Hashable, Sendable {
    var id: UUID
    var body: String
    var createdAt: Date
    var updatedAt: Date
    var pinnedAt: Date?
    var archivedAt: Date?
    var colorTag: Int?

    init(id: UUID = UUID(), body: String = "", createdAt: Date = Date(), updatedAt: Date = Date(),
         pinnedAt: Date? = nil, archivedAt: Date? = nil, colorTag: Int? = nil) {
        self.id = id
        self.body = body
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.pinnedAt = pinnedAt
        self.archivedAt = archivedAt
        self.colorTag = colorTag
    }

    var isPinned: Bool { pinnedAt != nil }
    var isArchived: Bool { archivedAt != nil }
    var tag: NoteTag? { colorTag.flatMap(NoteTag.init(rawValue:)) }

    var title: String { Note.title(of: body) }

    static func title(of body: String) -> String {
        for line in body.split(separator: "\n", omittingEmptySubsequences: true) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { return String(trimmed.prefix(120)) }
        }
        return "Untitled"
    }

    /// The first non-empty line after the title, for the list when nothing is searched.
    var preview: String {
        var seenTitle = false
        for line in body.split(separator: "\n", omittingEmptySubsequences: true) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            if seenTitle { return String(trimmed.prefix(200)) }
            seenTitle = true
        }
        return ""
    }
}

enum NoteTag: Int, CaseIterable, Identifiable, Sendable {
    case work = 1, snippets = 2, personal = 3
    var id: Int { rawValue }
    var name: String {
        switch self {
        case .work: "Work"
        case .snippets: "Snippets"
        case .personal: "Personal"
        }
    }
}

enum NoteSection: Int, CaseIterable, Identifiable, Sendable {
    case all, pinned, archive
    var id: Int { rawValue }
    var name: String {
        switch self {
        case .all: "All"
        case .pinned: "Pinned"
        case .archive: "Archive"
        }
    }
}

struct NoteCounts: Sendable, Equatable {
    var all = 0, pinned = 0, archive = 0
}

/// A note in the list, with the search rank when a search is active.
struct NoteListItem: Identifiable, Sendable, Hashable {
    var note: Note
    var rank: Double?
    var id: UUID { note.id }
}
