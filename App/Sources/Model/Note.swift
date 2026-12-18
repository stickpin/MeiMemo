import Foundation

/// One note. The title is not stored: it is the first non-empty line of the body.
struct Note: Identifiable, Hashable, Sendable {
    var id: UUID
    var body: String
    var createdAt: Date
    /// Last edit of the text: the list's order and "Edited …".
    var updatedAt: Date
    /// Last change of anything (text, pin, tag, archive), for sync.
    var changedAt: Date
    var pinnedAt: Date?
    var archivedAt: Date?
    var tagID: Int64?

    init(id: UUID = UUID(), body: String = "", createdAt: Date = Date(), updatedAt: Date = Date(),
         changedAt: Date? = nil, pinnedAt: Date? = nil, archivedAt: Date? = nil, tagID: Int64? = nil) {
        self.id = id
        self.body = body
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.changedAt = changedAt ?? updatedAt
        self.pinnedAt = pinnedAt
        self.archivedAt = archivedAt
        self.tagID = tagID
    }

    var isPinned: Bool { pinnedAt != nil }
    var isArchived: Bool { archivedAt != nil }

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

/// A tag the user defined in Settings: a name and a colour.
struct Tag: Identifiable, Hashable, Sendable, Codable {
    var id: Int64
    var name: String
    /// "#RRGGBB"
    var color: String
    var sortOrder: Int

    static let palette = ["#6699CC", "#99C794", "#C594C5", "#F9AE58", "#EC5F66", "#5FB4B4", "#AB7967", "#D8DEE9"]

    static func newID() -> Int64 { Int64.random(in: 1_000_000...Int64.max / 2) }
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
