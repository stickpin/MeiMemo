#if DEBUG
import Foundation

/// Debug builds only: `MeiMemo -selfTest YES` checks encryption, search and the sync file format
/// on temporary files, prints the results and quits (exit code 1 on a failure).
enum SelfTest {
    /// `-keyTest save|load` with `-databasePath`: keeps a sync key file across builds.
    static func keyTest() {
        guard let mode = UserDefaults.standard.string(forKey: "keyTest") else { return }
        let key = Data(repeating: 7, count: 32)
        if mode == "save" { KeychainKey.sync.save(key); print("KEYTEST saved") }
        else { print("KEYTEST load \(KeychainKey.sync.load() == key ? "OK" : "FAILED")") }
        exit(0)
    }

    static func runIfRequested() {
        keyTest()
        guard UserDefaults.standard.bool(forKey: "selfTest") else { return }
        var failures = 0
        func check(_ ok: Bool, _ what: String) {
            print((ok ? "PASS " : "FAIL ") + what)
            if !ok { failures += 1 }
        }
        do {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("MeiMemoSelfTest-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: dir) }
            let url = dir.appendingPathComponent("test.sqlite")

            var db: DatabaseManager? = try DatabaseManager(url: url, key: nil)
            try db!.insert([Note(body: "Nginx reverse proxy\nproxy_pass http://x"), Note(body: "Shopping\ncoffee"),
                            Note(body: "Ünïcode Straße notes\nmore")])
            let all = try db!.notes(section: .all, tags: [], search: nil).count
            check(all == 3, "plain database: 3 notes")
            check(try db!.notes(section: .all, tags: [], search: SearchQuery("PROXY")).count == 1, "FTS5 trigram search, any case")
            check(try db!.notes(section: .all, tags: [], search: SearchQuery("cof")).count == 1 && db!.notes(section: .all, tags: [], search: SearchQuery("co")).count == 2, "short search falls back to LIKE")
            check(try db!.notes(section: .all, tags: [], search: SearchQuery("straße")).count == 1, "non-ASCII search")
            let cipher = try db!.dbQueue.read { try String.fetchOne($0, sql: "PRAGMA cipher_version") }
            check(cipher != nil, "SQLCipher is linked (\(cipher ?? "none"))")
            check(try db!.tags().count == 3, "default tags exist")
            try db!.dbQueue.close()
            db = nil

            let key = try Vault.newKey()
            try DatabaseManager.convert(at: url, from: nil, to: key)
            let header = try Data(contentsOf: url).prefix(16)
            check(header != Data("SQLite format 3\0".utf8), "encrypted file has no plain SQLite header")
            check((try? DatabaseManager(url: url, key: nil)) == nil, "encrypted database does not open without the key")
            check((try? DatabaseManager(url: url, key: try Vault.newKey())) == nil, "encrypted database does not open with a wrong key")
            db = try DatabaseManager(url: url, key: key)
            check(try db!.notes(section: .all, tags: [], search: SearchQuery("proxy")).count == 1, "search works in the encrypted database")
            check(try db!.notes(section: .all, tags: [], search: nil).count == 3, "all notes survived encryption")
            try db!.dbQueue.close()
            db = nil

            let key2 = try Vault.newKey()
            try DatabaseManager.convert(at: url, from: key, to: key2)
            check((try? DatabaseManager(url: url, key: key)) == nil, "old key no longer opens after rekey")
            db = try DatabaseManager(url: url, key: key2)
            check(try db!.notes(section: .all, tags: [], search: nil).count == 3, "rekeyed database opens with the new key")
            try db!.dbQueue.close()
            db = nil

            try DatabaseManager.convert(at: url, from: key2, to: nil)
            db = try DatabaseManager(url: url, key: nil)
            check(try db!.notes(section: .all, tags: [], search: SearchQuery("proxy")).count == 1, "decrypted database opens and searches")
            try db!.dbQueue.close()

            let vault = try Vault(key: key, password: "correct horse")
            check((try? vault.unwrap(password: "correct horse")) == key, "vault unwraps with the password")
            check((try? vault.unwrap(password: "wrong")) == nil, "vault refuses a wrong password")
            let slow = FindPattern(text: "(a+)+$", regex: true)
            let began = Date()
            _ = try slow.matches(in: String(repeating: "a", count: 40) + "b")
            check(Date().timeIntervalSince(began) < 2, "a careless regular expression is stopped")
            let long = String(repeating: "lorem ipsum dolor\n", count: 50_000)
            let began2 = Date()
            check(try FindPattern(text: "ipsum").matches(in: long).results.count == 50_000, "50,000 matches in \(Int(Date().timeIntervalSince(began2) * 1000)) ms")
            KeychainKey.sync.save(key)
            check(KeychainKey.sync.exists && KeychainKey.sync.load() == key, "Secure Enclave key file: saved and read back")
            KeychainKey.sync.delete()
            KeychainKey.touchID.save(key)
            check(KeychainKey.touchID.exists, "Touch ID key file made (reading it needs a fingerprint)")
            KeychainKey.touchID.delete()

            let json = Data("{\"a\":1}".utf8)
            let sealed = try SyncEngine.encode(json, key: key)
            check(sealed != json && (try? SyncEngine.decode(sealed, key: key)) == json, "sync file encryption round trip")
            check((try? SyncEngine.decode(sealed, key: key2)) == nil, "sync file refuses a wrong key")
            check((try? SyncEngine.decode(json, key: nil)) == json, "plain sync file reads without a key")
        } catch {
            check(false, "unexpected error: \(error)")
        }
        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }
}
#endif
