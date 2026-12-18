import Foundation
import GRDB

/// The only place that talks to SQLite (GRDB built with SQLCipher). With a key the whole file is
/// encrypted (AES-256); without one it is plain SQLite.
final class DatabaseManager: Sendable {
    let dbQueue: DatabaseQueue
    let url: URL?

    /// ~/Library/Application Support/MeiMemo
    static func folderURL() throws -> URL {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                  appropriateFor: nil, create: true)
        let folder = support.appendingPathComponent("MeiMemo", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// ~/Library/Application Support/MeiMemo/MeiMemo.sqlite, or `-databasePath` for demos and tests.
    static func defaultURL() throws -> URL {
        if let custom = UserDefaults.standard.string(forKey: "databasePath") { return URL(fileURLWithPath: custom) }
        return try folderURL().appendingPathComponent("MeiMemo.sqlite")
    }

    /// Opens (or creates) the database. Throws if the key is wrong.
    init(url: URL, key: Data?) throws {
        self.url = url
        dbQueue = try DatabaseQueue(path: url.path, configuration: Self.configuration(key: key))
        try Self.migrator.migrate(dbQueue)
    }

    /// In-memory database, for tests.
    init() throws {
        url = nil
        dbQueue = try DatabaseQueue()
        try Self.migrator.migrate(dbQueue)
    }

    private static func configuration(key: Data?) -> Configuration {
        var config = Configuration()
        config.foreignKeysEnabled = true
        if let key {
            let pragma = keyPragma("key", key)
            config.prepareDatabase { db in try db.execute(sql: pragma) }
        }
        return config
    }

    /// `PRAGMA key = "x'…'"`: a raw 256-bit key, no passphrase derivation.
    private static func keyPragma(_ name: String, _ key: Data) -> String {
        "PRAGMA \(name) = \"x'\(key.map { String(format: "%02x", $0) }.joined())'\""
    }

    // MARK: Encryption of the whole file

    /// Rewrites a plain database file as an encrypted one (or the other way round), in place.
    /// The database must not be open elsewhere.
    static func convert(at url: URL, from oldKey: Data?, to newKey: Data?) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return }
        if let oldKey, let newKey {
            let queue = try DatabaseQueue(path: url.path, configuration: configuration(key: oldKey))
            try queue.writeWithoutTransaction { db in try db.execute(sql: keyPragma("rekey", newKey)) }
            try queue.close()
            return
        }
        let temp = url.deletingLastPathComponent().appendingPathComponent(".MeiMemo-convert-\(UUID().uuidString).sqlite")
        let source = try DatabaseQueue(path: url.path, configuration: configuration(key: oldKey))
        let attachKey = newKey.map { "x'\($0.map { String(format: "%02x", $0) }.joined())'" } ?? ""
        try source.writeWithoutTransaction { db in
            try db.execute(sql: "ATTACH DATABASE ? AS converted KEY \"\(attachKey)\"", arguments: [temp.path])
            _ = try Row.fetchAll(db, sql: "SELECT sqlcipher_export('converted')")
            try db.execute(sql: "DETACH DATABASE converted")
        }
        try source.close()
        // Rebuild the search index in the new file rather than trusting the copy of its shadow tables.
        let check = try DatabaseQueue(path: temp.path, configuration: configuration(key: newKey))
        try check.write { db in
            try db.execute(sql: "DELETE FROM note_fts; INSERT INTO note_fts(noteId, body) SELECT id, body FROM note")
            guard try Int.fetchOne(db, sql: "PRAGMA user_version") != nil else { throw DatabaseError(message: "copy failed") }
        }
        try check.close()
        for suffix in ["", "-wal", "-shm", "-journal"] {
            try? fm.removeItem(atPath: url.path + suffix)
        }
        try fm.moveItem(at: temp, to: url)
    }

    // MARK: Schema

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
        migrator.registerMigration("v2: tags, sync") { db in
            try db.execute(sql: """
                ALTER TABLE note ADD COLUMN changedAt DATETIME;
                UPDATE note SET changedAt = updatedAt;

                CREATE TABLE tag (
                    id INTEGER PRIMARY KEY NOT NULL,
                    name TEXT NOT NULL,
                    color TEXT NOT NULL,
                    sortOrder INTEGER NOT NULL DEFAULT 0
                );
                INSERT INTO tag VALUES (1, 'Work', '#6699CC', 0), (2, 'Snippets', '#99C794', 1), (3, 'Personal', '#C594C5', 2);

                -- Deleted notes, so the deletion reaches other Macs.
                CREATE TABLE tombstone (id TEXT PRIMARY KEY NOT NULL, deletedAt DATETIME NOT NULL);

                -- What this Mac last wrote to or read from the sync folder, per note ("tags" for the tags).
                CREATE TABLE sync_state (id TEXT PRIMARY KEY NOT NULL, changedAt DATETIME NOT NULL, fileDate DATETIME);

                CREATE TABLE meta (key TEXT PRIMARY KEY NOT NULL, value TEXT);
                """)
        }
        return migrator
    }

    // MARK: Reading notes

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
        try dbQueue.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM note WHERE id = ?", arguments: [id.uuidString]).map(Self.note(from:))
        }
    }

    /// Notes in a section, filtered by tags and a search. Pinned notes come first; then, when
    /// searching, the best matches (FTS5 bm25 rank), otherwise the most recently edited.
    func notes(section: NoteSection, tags: Set<Int64>, search: SearchQuery?) throws -> [NoteListItem] {
        var conditions: [String] = []
        var arguments: [any DatabaseValueConvertible] = []
        switch section {
        case .all: conditions.append("note.archivedAt IS NULL")
        case .pinned: conditions.append("note.archivedAt IS NULL AND note.pinnedAt IS NOT NULL")
        case .archive: conditions.append("note.archivedAt IS NOT NULL")
        }
        if !tags.isEmpty {
            conditions.append("note.colorTag IN (\(tags.map { _ in "?" }.joined(separator: ",")))")
            arguments += Array(tags)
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
                NoteListItem(note: Self.note(from: row), rank: row["searchRank"])
            }
        }
    }

    private static func note(from row: Row) -> Note {
        let updated: Date = row["updatedAt"]
        return Note(id: UUID(uuidString: row["id"]) ?? UUID(), body: row["body"], createdAt: row["createdAt"],
                    updatedAt: updated, changedAt: row["changedAt"] ?? updated, pinnedAt: row["pinnedAt"],
                    archivedAt: row["archivedAt"], tagID: row["colorTag"])
    }

    private static func arguments(for note: Note) -> StatementArguments {
        [note.id.uuidString, note.body, note.createdAt, note.updatedAt, note.changedAt, note.pinnedAt,
         note.archivedAt, note.tagID]
    }

    // MARK: Writing notes

    private static let upsertSQL = """
        INSERT INTO note (id, body, createdAt, updatedAt, changedAt, pinnedAt, archivedAt, colorTag)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET body = excluded.body, createdAt = excluded.createdAt,
            updatedAt = excluded.updatedAt, changedAt = excluded.changedAt, pinnedAt = excluded.pinnedAt,
            archivedAt = excluded.archivedAt, colorTag = excluded.colorTag
        """

    func insert(_ notes: [Note]) throws {
        try dbQueue.write { db in
            for note in notes { try db.execute(sql: Self.upsertSQL, arguments: Self.arguments(for: note)) }
        }
    }

    func insert(_ note: Note) throws { try insert([note]) }

    func update(_ note: Note) throws { try insert([note]) }

    func updateBody(id: UUID, body: String, at date: Date) throws {
        try dbQueue.write { db in
            try db.execute(sql: "UPDATE note SET body = ?, updatedAt = ?, changedAt = ? WHERE id = ?",
                           arguments: [body, date, date, id.uuidString])
        }
    }

    /// Deletes a note and remembers the deletion for sync.
    func delete(id: UUID, at date: Date = Date()) throws {
        try dbQueue.write { db in
            try db.execute(sql: "DELETE FROM note WHERE id = ?", arguments: [id.uuidString])
            try db.execute(sql: "INSERT OR REPLACE INTO tombstone (id, deletedAt) VALUES (?, ?)",
                           arguments: [id.uuidString, date])
        }
    }

    // MARK: Tags

    func tags() throws -> [Tag] {
        try dbQueue.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM tag ORDER BY sortOrder, name").map {
                Tag(id: $0["id"], name: $0["name"], color: $0["color"], sortOrder: $0["sortOrder"])
            }
        }
    }

    /// Replaces the whole tag list. Notes whose tag is gone lose it.
    func saveTags(_ tags: [Tag], changedAt: Date) throws {
        try dbQueue.write { db in
            try db.execute(sql: "DELETE FROM tag")
            for (i, tag) in tags.enumerated() {
                try db.execute(sql: "INSERT INTO tag (id, name, color, sortOrder) VALUES (?, ?, ?, ?)",
                               arguments: [tag.id, tag.name, tag.color, i])
            }
            try db.execute(sql: "UPDATE note SET colorTag = NULL WHERE colorTag IS NOT NULL AND colorTag NOT IN (SELECT id FROM tag)")
            try Self.setMeta(db, "tagsChangedAt", String(changedAt.timeIntervalSince1970))
        }
    }

    func tagsChangedAt() throws -> Date? {
        try dbQueue.read { db in
            try String.fetchOne(db, sql: "SELECT value FROM meta WHERE key = 'tagsChangedAt'")
                .flatMap(Double.init).map(Date.init(timeIntervalSince1970:))
        }
    }

    private static func setMeta(_ db: Database, _ key: String, _ value: String?) throws {
        try db.execute(sql: "INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)", arguments: [key, value])
    }

    // MARK: Sync bookkeeping

    struct SyncEntry: Sendable {
        var changedAt: Date
        var fileDate: Date?
    }

    /// Every note and deletion with the time it last changed.
    func localChanges() throws -> [String: (changedAt: Date, deleted: Bool)] {
        try dbQueue.read { db in
            var result: [String: (Date, Bool)] = [:]
            for row in try Row.fetchAll(db, sql: "SELECT id, deletedAt FROM tombstone") {
                result[row["id"]] = (row["deletedAt"], true)
            }
            for row in try Row.fetchAll(db, sql: "SELECT id, COALESCE(changedAt, updatedAt) AS c FROM note") {
                result[row["id"]] = (row["c"], false)
            }
            return result
        }
    }

    func syncStates() throws -> [String: SyncEntry] {
        try dbQueue.read { db in
            var result: [String: SyncEntry] = [:]
            for row in try Row.fetchAll(db, sql: "SELECT * FROM sync_state") {
                result[row["id"]] = SyncEntry(changedAt: row["changedAt"], fileDate: row["fileDate"])
            }
            return result
        }
    }

    func recordSynced(id: String, changedAt: Date, fileDate: Date?) throws {
        try dbQueue.write { db in
            try db.execute(sql: "INSERT OR REPLACE INTO sync_state (id, changedAt, fileDate) VALUES (?, ?, ?)",
                           arguments: [id, changedAt, fileDate])
        }
    }

    func resetSyncState() throws {
        try dbQueue.write { db in try db.execute(sql: "DELETE FROM sync_state") }
    }

    func tombstoneDate(id: String) throws -> Date? {
        try dbQueue.read { db in try Date.fetchOne(db, sql: "SELECT deletedAt FROM tombstone WHERE id = ?", arguments: [id]) }
    }

    /// A note from another Mac replaces the local one.
    func applyRemote(_ note: Note) throws {
        try dbQueue.write { db in
            try db.execute(sql: "DELETE FROM tombstone WHERE id = ?", arguments: [note.id.uuidString])
            try db.execute(sql: Self.upsertSQL, arguments: Self.arguments(for: note))
        }
    }

    func applyRemoteDeletion(id: String, at date: Date) throws {
        try dbQueue.write { db in
            try db.execute(sql: "DELETE FROM note WHERE id = ?", arguments: [id])
            try db.execute(sql: "INSERT OR REPLACE INTO tombstone (id, deletedAt) VALUES (?, ?)", arguments: [id, date])
        }
    }

    /// Forgets deletions made before `date` (their markers are removed from iCloud too).
    func purgeTombstones(before date: Date) throws {
        try dbQueue.write { db in
            try db.execute(sql: "DELETE FROM sync_state WHERE id IN (SELECT id FROM tombstone WHERE deletedAt < ?)", arguments: [date])
            try db.execute(sql: "DELETE FROM tombstone WHERE deletedAt < ?", arguments: [date])
        }
    }

    func noteForSync(id: String) throws -> Note? {
        try UUID(uuidString: id).flatMap { try note(id: $0) }
    }
}
