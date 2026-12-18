import Foundation
import GRDB

/// The only place that talks to SQLite. Everything else goes through these methods, so that
/// encryption (SQLCipher, milestone 2) only has to change how the database is opened here.
final class DatabaseManager: Sendable {
    let dbQueue: DatabaseQueue

    /// ~/Library/Application Support/MeiMemo/MeiMemo.sqlite
    static func defaultURL() throws -> URL {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                  appropriateFor: nil, create: true)
        let folder = support.appendingPathComponent("MeiMemo", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("MeiMemo.sqlite")
    }

    init(url: URL) throws {
        var config = Configuration()
        config.foreignKeysEnabled = true
        // Milestone 2: config.prepareDatabase { db in try db.usePassphrase(key) } with SQLCipher.
        dbQueue = try DatabaseQueue(path: url.path, configuration: config)
        try Self.migrator.migrate(dbQueue)
    }

    /// In-memory database, for previews and tests.
    init() throws {
        dbQueue = try DatabaseQueue()
        try Self.migrator.migrate(dbQueue)
    }

    private static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.execute(sql: """
                CREATE TABLE note (
                    id TEXT PRIMARY KEY NOT NULL,
                    body TEXT NOT NULL DEFAULT '',
                    createdAt DATETIME NOT NULL,
                    updatedAt DATETIME NOT NULL,
                    pinnedAt DATETIME,
                    archivedAt DATETIME,
                    colorTag INTEGER
                );
                CREATE INDEX note_updatedAt ON note(updatedAt);

                -- Full-text index of every body. The trigram tokenizer matches any substring of
                -- three or more characters, case-insensitively, like a find in an editor.
                CREATE VIRTUAL TABLE note_fts USING fts5(noteId UNINDEXED, body, tokenize = 'trigram');

                CREATE TRIGGER note_ai AFTER INSERT ON note BEGIN
                    INSERT INTO note_fts(noteId, body) VALUES (new.id, new.body);
                END;
                CREATE TRIGGER note_ad AFTER DELETE ON note BEGIN
                    DELETE FROM note_fts WHERE noteId = old.id;
                END;
                CREATE TRIGGER note_au AFTER UPDATE OF body ON note BEGIN
                    UPDATE note_fts SET body = new.body WHERE noteId = old.id;
                END;
                """)
        }
        return migrator
    }

    // MARK: Reading

    func counts() throws -> NoteCounts {
        try dbQueue.read { db in
            let row = try Row.fetchOne(db, sql: """
                SELECT
                    COUNT(*) FILTER (WHERE archivedAt IS NULL) AS allCount,
                    COUNT(*) FILTER (WHERE archivedAt IS NULL AND pinnedAt IS NOT NULL) AS pinnedCount,
                    COUNT(*) FILTER (WHERE archivedAt IS NOT NULL) AS archiveCount
                FROM note
                """)
            return NoteCounts(all: row?["allCount"] ?? 0, pinned: row?["pinnedCount"] ?? 0,
                              archive: row?["archiveCount"] ?? 0)
        }
    }

    func note(id: UUID) throws -> Note? {
        try dbQueue.read { db in try NoteRecord.fetchOne(db, key: id.uuidString)?.note }
    }

    /// Notes in a section, filtered by tags and a search. Pinned notes come first; then, when
    /// searching, the best matches (FTS5 bm25 rank), otherwise the most recently edited.
    func notes(section: NoteSection, tags: Set<NoteTag>, search: SearchQuery?) throws -> [NoteListItem] {
        var conditions: [String] = []
        var arguments: [any DatabaseValueConvertible] = []
        switch section {
        case .all: conditions.append("note.archivedAt IS NULL")
        case .pinned: conditions.append("note.archivedAt IS NULL AND note.pinnedAt IS NOT NULL")
        case .archive: conditions.append("note.archivedAt IS NOT NULL")
        }
        if !tags.isEmpty {
            conditions.append("note.colorTag IN (\(tags.map { _ in "?" }.joined(separator: ",")))")
            arguments += tags.map(\.rawValue)
        }
        let pinnedFirst = section == .archive ? "" : "(note.pinnedAt IS NULL), "

        return try dbQueue.read { db in
            let sql: String
            if let search, search.usesFullText {
                conditions.append("note_fts MATCH ?")
                arguments.append(search.ftsExpression)
                sql = """
                    SELECT note.*, note_fts.rank AS searchRank
                    FROM note_fts JOIN note ON note.id = note_fts.noteId
                    WHERE \(conditions.joined(separator: " AND "))
                    ORDER BY \(pinnedFirst)note_fts.rank, note.updatedAt DESC
                    """
            } else {
                if let search {
                    for term in search.terms {
                        conditions.append("note.body LIKE ? ESCAPE '\\'")
                        arguments.append("%" + SearchQuery.escapeLike(term) + "%")
                    }
                }
                sql = """
                    SELECT note.*, NULL AS searchRank FROM note
                    WHERE \(conditions.joined(separator: " AND "))
                    ORDER BY \(pinnedFirst)note.updatedAt DESC
                    """
            }
            return try Row.fetchAll(db, sql: sql, arguments: StatementArguments(arguments)).map { row in
                NoteListItem(note: NoteRecord(row: row).note, rank: row["searchRank"])
            }
        }
    }

    // MARK: Writing

    func insert(_ note: Note) throws {
        try dbQueue.write { db in try NoteRecord(note).insert(db) }
    }

    /// Inserts many notes in one transaction (import).
    func insert(_ notes: [Note]) throws {
        try dbQueue.write { db in
            for note in notes { try NoteRecord(note).insert(db) }
        }
    }

    func update(_ note: Note) throws {
        try dbQueue.write { db in try NoteRecord(note).update(db) }
    }

    func updateBody(id: UUID, body: String, at date: Date) throws {
        try dbQueue.write { db in
            try db.execute(sql: "UPDATE note SET body = ?, updatedAt = ? WHERE id = ?",
                           arguments: [body, date, id.uuidString])
        }
    }

    func delete(id: UUID) throws {
        _ = try dbQueue.write { db in try NoteRecord.deleteOne(db, key: id.uuidString) }
    }
}

/// GRDB mapping of `Note`, kept here so no other file depends on the database library.
private struct NoteRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "note"
    var id: String
    var body: String
    var createdAt: Date
    var updatedAt: Date
    var pinnedAt: Date?
    var archivedAt: Date?
    var colorTag: Int?

    init(_ note: Note) {
        id = note.id.uuidString
        body = note.body
        createdAt = note.createdAt
        updatedAt = note.updatedAt
        pinnedAt = note.pinnedAt
        archivedAt = note.archivedAt
        colorTag = note.colorTag
    }

    init(row: Row) {
        id = row["id"]
        body = row["body"]
        createdAt = row["createdAt"]
        updatedAt = row["updatedAt"]
        pinnedAt = row["pinnedAt"]
        archivedAt = row["archivedAt"]
        colorTag = row["colorTag"]
    }

    var note: Note {
        Note(id: UUID(uuidString: id) ?? UUID(), body: body, createdAt: createdAt, updatedAt: updatedAt,
             pinnedAt: pinnedAt, archivedAt: archivedAt, colorTag: colorTag)
    }
}
