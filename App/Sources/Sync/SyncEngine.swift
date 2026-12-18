import CryptoKit
import Foundation

/// Sync through iCloud Drive: every note is one small file in
/// iCloud Drive/MeiMemo/notes/<id>.mmnote, deletions are kept as small "deleted" files, and the
/// tags are tags.mmdata. Each Mac merges note by note; the most recent change wins.
///
/// When the notes have a password, the files are encrypted (AES-256-GCM) with the notes key and
/// vault.json holds that key wrapped with the password, so another Mac can join with the password.
/// (CloudKit would need an Apple developer signature; MeiMemo is signed ad hoc like the other Mei apps.)
@MainActor @Observable
final class SyncEngine {
    enum Status: Equatable {
        case off
        case unavailable(String)
        case idle(Date?)
        case syncing
        /// The iCloud copy has a password this Mac does not know yet.
        case needsPassword
        case failed(String)
    }

    private(set) var status: Status = .off
    private(set) var lastSync: Date?
    private var timer: Timer?
    private var pending: Task<Void, Never>?

    static let enabledKey = "syncEnabled"
    var isEnabled: Bool { UserDefaults.standard.bool(forKey: Self.enabledKey) }

    /// iCloud Drive/MeiMemo (or `-syncFolder` for tests).
    static var folder: URL {
        if let custom = UserDefaults.standard.string(forKey: "syncFolder") { return URL(fileURLWithPath: custom) }
        // A test database never syncs with the real iCloud folder.
        if UserDefaults.standard.string(forKey: "databasePath") != nil {
            return FileManager.default.temporaryDirectory.appendingPathComponent("MeiMemo-test-sync", isDirectory: true)
        }
        return iCloudDrive.appendingPathComponent("MeiMemo", isDirectory: true)
    }
    static var iCloudDrive: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
    }
    static var notesFolder: URL { folder.appendingPathComponent("notes", isDirectory: true) }
    static var vaultURL: URL { folder.appendingPathComponent("vault.json") }
    static var tagsURL: URL { folder.appendingPathComponent("tags.mmdata") }

    static var iCloudDriveAvailable: Bool {
        UserDefaults.standard.string(forKey: "syncFolder") != nil
            || FileManager.default.fileExists(atPath: iCloudDrive.path)
    }

    var statusText: String {
        switch status {
        case .off: "Local only"
        case .unavailable: "iCloud Drive is off"
        case .syncing: "Syncing…"
        case .needsPassword: "iCloud: password needed"
        case .failed: "iCloud: sync problem"
        case .idle(let date):
            if let date { "iCloud · synced \(date.formatted(date: .omitted, time: .shortened))" } else { "iCloud" }
        }
    }

    // MARK: Scheduling

    func start(_ model: AppModel) {
        timer?.invalidate()
        guard isEnabled else { status = .off; return }
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self, weak model] _ in
            MainActor.assumeIsolated {
                guard let self, let model else { return }
                self.run(model)
            }
        }
        run(model)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        pending?.cancel()
        status = .off
    }

    /// A local change: sync a few seconds later.
    func schedule(_ model: AppModel) {
        guard isEnabled else { return }
        pending?.cancel()
        pending = Task { [weak self, weak model] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self, let model else { return }
            self.run(model)
        }
    }

    func run(_ model: AppModel) {
        guard isEnabled else { status = .off; return }
        guard Self.iCloudDriveAvailable else {
            status = .unavailable("Turn on iCloud Drive in System Settings > Apple Account > iCloud.")
            return
        }
        guard let db = model.db else { return }   // locked
        status = .syncing
        do {
            let changed = try pass(db: db, model: model)
            lastSync = Date()
            if status == .syncing { status = .idle(lastSync) }
            if changed { model.didSyncChanges() }
        } catch SyncError.needsPassword {
            status = .needsPassword
        } catch {
            status = .failed(error.localizedDescription)
            NSLog("MeiMemo sync: \(error)")
        }
    }

    // MARK: One pass

    enum SyncError: LocalizedError {
        case needsPassword
        var errorDescription: String? { "The notes in iCloud have a password this Mac does not know yet." }
    }

    private struct Record: Codable {
        var id: String
        var deleted: Bool
        var changedAt: Int64
        var body: String?
        var createdAt: Int64?
        var updatedAt: Int64?
        var pinnedAt: Int64?
        var archivedAt: Int64?
        var tagID: Int64?
    }

    private struct TagsRecord: Codable {
        var changedAt: Int64
        var tags: [Tag]
    }

    private static func ms(_ date: Date) -> Int64 { Int64((date.timeIntervalSince1970 * 1000).rounded()) }
    private static func date(_ ms: Int64) -> Date { Date(timeIntervalSince1970: Double(ms) / 1000) }

    /// Returns true when notes or tags on this Mac changed.
    private func pass(db: DatabaseManager, model: AppModel) throws -> Bool {
        let fm = FileManager.default
        try fm.createDirectory(at: Self.notesFolder, withIntermediateDirectories: true)

        // Which key the files use: the iCloud vault decides.
        let key = try model.syncKey()
        var changed = false
        var states = try db.syncStates()
        let local = try db.localChanges()

        // Pull: files that changed since this Mac last saw them.
        let files = (try? fm.contentsOfDirectory(at: Self.notesFolder, includingPropertiesForKeys: [.contentModificationDateKey],
                                                 options: [.skipsHiddenFiles])) ?? []
        var remoteIDs = Set<String>()
        var rewrite = Set<String>()
        var expiredFiles: [URL] = []
        let cutoff = Self.markerCutoff
        for file in files where file.pathExtension == "mmnote" {
            let id = file.deletingPathExtension().lastPathComponent
            remoteIDs.insert(id)
            let fileDate = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let state = states[id], let fileDate, let known = state.fileDate,
               abs(known.timeIntervalSince(fileDate)) < 0.001 { continue }
            guard let data = try? Data(contentsOf: file),
                  let record = try? JSONDecoder().decode(Record.self, from: Self.decode(data, key: key)) else { continue }
            // Written before the notes got (or lost) their password: write it again the current way.
            if data.starts(with: Self.magic) != (key != nil) { rewrite.insert(id) }
            let localChange = local[id].map { Self.ms($0.changedAt) }
            if localChange == nil || record.changedAt > localChange! {
                if record.deleted {
                    if local[id]?.deleted != true { try db.applyRemoteDeletion(id: id, at: Self.date(record.changedAt)) }
                } else if let body = record.body, let uuid = UUID(uuidString: id) {
                    try db.applyRemote(Note(id: uuid, body: body,
                                            createdAt: Self.date(record.createdAt ?? record.changedAt),
                                            updatedAt: Self.date(record.updatedAt ?? record.changedAt),
                                            changedAt: Self.date(record.changedAt),
                                            pinnedAt: record.pinnedAt.map(Self.date), archivedAt: record.archivedAt.map(Self.date),
                                            tagID: record.tagID))
                }
                changed = true
            }
            // Remember what the file holds; a newer local version is written below.
            try db.recordSynced(id: id, changedAt: Self.date(record.changedAt), fileDate: fileDate)
            states[id] = DatabaseManager.SyncEntry(changedAt: Self.date(record.changedAt), fileDate: fileDate)
            if record.deleted, let cutoff, record.changedAt < Self.ms(cutoff) { expiredFiles.append(file) }
        }

        // Push: local changes the folder does not have yet.
        for (id, change) in try db.localChanges() {
            let changeMS = Self.ms(change.changedAt)
            if let state = states[id], Self.ms(state.changedAt) >= changeMS, !rewrite.contains(id),
               remoteIDs.contains(id) || change.deleted { continue }   // a marker another Mac already removed stays removed
            if change.deleted, let cutoff, change.changedAt < cutoff { continue }
            var record = Record(id: id, deleted: change.deleted, changedAt: changeMS)
            if !change.deleted {
                guard let note = try db.noteForSync(id: id) else { continue }
                record.body = note.body
                record.createdAt = Self.ms(note.createdAt)
                record.updatedAt = Self.ms(note.updatedAt)
                record.pinnedAt = note.pinnedAt.map(Self.ms)
                record.archivedAt = note.archivedAt.map(Self.ms)
                record.tagID = note.tagID
            }
            let url = Self.notesFolder.appendingPathComponent("\(id).mmnote")
            try Self.encode(try JSONEncoder().encode(record), key: key).write(to: url, options: .atomic)
            let fileDate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            try db.recordSynced(id: id, changedAt: change.changedAt, fileDate: fileDate)
        }

        // Tags: the whole list, most recent wins.
        let localTagsChange = try db.tagsChangedAt().map(Self.ms) ?? 0
        let tagsState = states["tags"]
        let tagsFileDate = (try? Self.tagsURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        var tagsSynced = tagsState.map { Self.ms($0.changedAt) } ?? -1
        var rewriteTags = false
        if let tagsFileDate, tagsState?.fileDate.map({ abs($0.timeIntervalSince(tagsFileDate)) < 0.001 }) != true,
           let data = try? Data(contentsOf: Self.tagsURL),
           let record = try? JSONDecoder().decode(TagsRecord.self, from: Self.decode(data, key: key)) {
            rewriteTags = data.starts(with: Self.magic) != (key != nil)
            if record.changedAt > localTagsChange {
                try db.saveTags(record.tags, changedAt: Self.date(record.changedAt))
                changed = true
            }
            tagsSynced = record.changedAt
            try db.recordSynced(id: "tags", changedAt: Self.date(tagsSynced), fileDate: tagsFileDate)
        }
        if localTagsChange > tagsSynced || tagsFileDate == nil || rewriteTags {
            let record = TagsRecord(changedAt: localTagsChange, tags: try db.tags())
            try Self.encode(try JSONEncoder().encode(record), key: key).write(to: Self.tagsURL, options: .atomic)
            let fileDate = (try? Self.tagsURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            try db.recordSynced(id: "tags", changedAt: Self.date(localTagsChange), fileDate: fileDate)
        }
        // Deletion markers older than the setting: gone from iCloud and from this Mac.
        for file in expiredFiles { try? fm.removeItem(at: file) }
        if let cutoff { try db.purgeTombstones(before: cutoff) }
        return changed
    }

    // MARK: Deletion markers

    static let markerDaysKey = "deletionMarkerDays"
    static let markerDayChoices = [7, 14, 30, 60, 90, 180, 0]   // 0 = never

    /// Markers of deletions before this date are removed; nil = keep them.
    static var markerCutoff: Date? {
        let days = UserDefaults.standard.object(forKey: markerDaysKey) as? Int ?? 30
        return days > 0 ? Date().addingTimeInterval(-Double(days) * 86_400) : nil
    }

    // MARK: File encoding

    nonisolated private static let magic = Data("MEIMEMO-AESGCM1\n".utf8)

    nonisolated static func encode(_ json: Data, key: Data?) throws -> Data {
        guard let key else { return json }
        return magic + (try AES.GCM.seal(json, using: SymmetricKey(data: key)).combined!)
    }

    nonisolated static func decode(_ data: Data, key: Data?) throws -> Data {
        guard data.starts(with: magic) else { return data }
        guard let key else { throw SyncError.needsPassword }
        return try AES.GCM.open(AES.GCM.SealedBox(combined: data.dropFirst(magic.count)), using: SymmetricKey(data: key))
    }
}
