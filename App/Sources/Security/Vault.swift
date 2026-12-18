import CommonCrypto
import CryptoKit
import Foundation
import Security

/// The notes key, wrapped with the password. The key is 32 random bytes: it encrypts the
/// database (SQLCipher) and the notes in the sync folder (AES-GCM). The password only unwraps
/// it, so changing the password re-wraps the same key and nothing has to be re-encrypted.
struct Vault: Codable, Equatable, Sendable {
    var version = 1
    /// Identifies the key without revealing it (first bytes of its SHA-256).
    var keyID: String
    var salt: Data
    var rounds: Int
    /// AES-GCM (nonce + ciphertext + tag) of the key, with the PBKDF2-SHA256 of the password.
    var wrappedKey: Data

    static let rounds = 600_000

    enum VaultError: LocalizedError {
        case wrongPassword, randomFailed
        var errorDescription: String? {
            switch self {
            case .wrongPassword: "The password is not correct."
            case .randomFailed: "Could not create a random key."
            }
        }
    }

    static func newKey() throws -> Data {
        var bytes = Data(count: 32)
        let status = bytes.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 32, $0.baseAddress!) }
        guard status == errSecSuccess else { throw VaultError.randomFailed }
        return bytes
    }

    static func keyID(of key: Data) -> String {
        SHA256.hash(data: key).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    init(key: Data, password: String) throws {
        var salt = Data(count: 16)
        _ = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        self.salt = salt
        self.rounds = Self.rounds
        self.keyID = Self.keyID(of: key)
        let wrapping = Self.derive(password: password, salt: salt, rounds: rounds)
        wrappedKey = try AES.GCM.seal(key, using: wrapping).combined!
    }

    func unwrap(password: String) throws -> Data {
        let wrapping = Self.derive(password: password, salt: salt, rounds: rounds)
        guard let box = try? AES.GCM.SealedBox(combined: wrappedKey),
              let key = try? AES.GCM.open(box, using: wrapping),
              Self.keyID(of: key) == keyID else { throw VaultError.wrongPassword }
        return key
    }

    private static func derive(password: String, salt: Data, rounds: Int) -> SymmetricKey {
        var derived = Data(count: 32)
        let passwordData = Data(password.utf8)
        _ = derived.withUnsafeMutableBytes { out in
            salt.withUnsafeBytes { saltBytes in
                passwordData.withUnsafeBytes { pw in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                                         pw.baseAddress?.assumingMemoryBound(to: CChar.self), passwordData.count,
                                         saltBytes.baseAddress?.assumingMemoryBound(to: UInt8.self), salt.count,
                                         CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(rounds),
                                         out.baseAddress?.assumingMemoryBound(to: UInt8.self), 32)
                }
            }
        }
        return SymmetricKey(data: derived)
    }

    // MARK: Files

    static func load(from url: URL) -> Vault? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Vault.self, from: data)
    }

    func save(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}

/// Copies of the notes key in the login keychain:
/// - `touchID`: read only after Touch ID succeeds, to unlock without typing the password.
/// - `sync`: on a Mac without a password whose iCloud copy has one, so it can keep syncing.
/// (A keychain item that macOS itself guards with Touch ID needs an Apple developer signature;
/// MeiMemo is signed ad hoc like the other Mei apps.)
enum KeychainKey: String {
    case touchID = "notes-key"
    case sync = "sync-key"

    private static let service = "app.meimemo.MeiMemo"

    func save(_ key: Data) {
        delete()
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: Self.service, kSecAttrAccount as String: rawValue,
                                    kSecAttrLabel as String: "MeiMemo notes key",
                                    kSecValueData as String: key]
        SecItemAdd(query as CFDictionary, nil)
    }

    func load() -> Data? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: Self.service, kSecAttrAccount as String: rawValue,
                                    kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    func delete() {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: Self.service, kSecAttrAccount as String: rawValue]
        SecItemDelete(query as CFDictionary)
    }
}
