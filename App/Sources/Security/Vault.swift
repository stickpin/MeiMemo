import CommonCrypto
import CryptoKit
import LocalAuthentication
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
/// The notes key kept on this Mac, for Touch ID and for sync without a password.
///
/// The key is encrypted for a Secure Enclave key of its own, which never leaves this Mac; the
/// Touch ID one only works after a fingerprint. The files are useless anywhere else. This
/// doesn't use the keychain: an app signed without a developer certificate counts as a new app
/// after every update, and macOS then refused (or asked again for) the keychain item.
/// Adding or removing a fingerprint makes the Touch ID file invalid; the password is needed
/// once, and the file is made again.
enum KeychainKey: String {
    case touchID = "notes-key"
    case sync = "sync-key"

    private struct Stored: Codable {
        var enclaveKey: Data
        var publicKey: Data
        var sealedKey: Data
    }

    private var file: URL {
        let folder = (try? DatabaseManager.defaultURL())?.deletingLastPathComponent() ?? FileManager.default.temporaryDirectory
        return folder.appendingPathComponent("\(rawValue).enclave")
    }

    var exists: Bool { FileManager.default.fileExists(atPath: file.path) }

    func save(_ key: Data) {
        delete()
        guard SecureEnclave.isAvailable else { return }
        var flags: SecAccessControlCreateFlags = [.privateKeyUsage]
        if self == .touchID { flags.insert(.biometryCurrentSet) }
        guard let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, flags, nil),
              let enclaveKey = try? SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: access) else { return }
        let oneTime = P256.KeyAgreement.PrivateKey()
        guard let secret = try? oneTime.sharedSecretFromKeyAgreement(with: enclaveKey.publicKey),
              let sealed = try? ChaChaPoly.seal(key, using: wrapping(secret)) else { return }
        let stored = Stored(enclaveKey: enclaveKey.dataRepresentation, publicKey: oneTime.publicKey.rawRepresentation,
                            sealedKey: sealed.combined)
        guard let data = try? JSONEncoder().encode(stored) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    /// The key; for Touch ID pass the context that just checked the fingerprint, so there is no
    /// second question. A file that can no longer be opened (fingerprints changed) is removed.
    func load(context: LAContext? = nil) -> Data? {
        guard let data = try? Data(contentsOf: file),
              let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return nil }
        do {
            let enclaveKey = try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: stored.enclaveKey,
                                                                            authenticationContext: context)
            let publicKey = try P256.KeyAgreement.PublicKey(rawRepresentation: stored.publicKey)
            let secret = try enclaveKey.sharedSecretFromKeyAgreement(with: publicKey)
            return try ChaChaPoly.open(ChaChaPoly.SealedBox(combined: stored.sealedKey), using: wrapping(secret))
        } catch {
            if (error as NSError).domain != LAError.errorDomain { delete() }
            return nil
        }
    }

    func delete() {
        try? FileManager.default.removeItem(at: file)
    }

    private func wrapping(_ secret: SharedSecret) -> SymmetricKey {
        secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data("MeiMemo".utf8),
                                       sharedInfo: Data(rawValue.utf8), outputByteCount: 32)
    }

    /// Version 1.0 kept the keys in the login keychain. Removes those items (nothing is read
    /// from them, so macOS doesn't ask about them again).
    static func removeOldKeychainItems() {
        for account in ["notes-key", "sync-key"] {
            let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                        kSecAttrService as String: "app.meimemo.MeiMemo", kSecAttrAccount as String: account]
            SecItemDelete(query as CFDictionary)
        }
    }
}
