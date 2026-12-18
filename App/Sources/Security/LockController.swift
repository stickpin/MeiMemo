import AppKit
import LocalAuthentication
import Observation

/// The password lock: whether the notes have a password, whether they are open right now,
/// Touch ID, and locking after a while or when the Mac sleeps.
@MainActor @Observable
final class LockController {
    /// The notes key, wrapped with the password; nil when the notes have no password.
    private(set) var vault: Vault?
    /// The notes key while unlocked.
    private(set) var key: Data?
    var isLocked: Bool { vault != nil && key == nil }
    var hasPassword: Bool { vault != nil }

    enum Defaults {
        static let touchID = "unlockWithTouchID"
        static let autoLock = "autoLockMinutes"
        static let lockOnSleep = "lockOnSleep"
    }

    var touchIDEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Defaults.touchID) }
        set { UserDefaults.standard.set(newValue, forKey: Defaults.touchID) }
    }
    /// 0 = never.
    var autoLockMinutes: Int {
        get { UserDefaults.standard.object(forKey: Defaults.autoLock) as? Int ?? 15 }
        set { UserDefaults.standard.set(newValue, forKey: Defaults.autoLock) }
    }
    var lockOnSleep: Bool {
        get { UserDefaults.standard.object(forKey: Defaults.lockOnSleep) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Defaults.lockOnSleep) }
    }

    private var lastActivity = Date()
    private var monitor: Any?
    private var timer: Timer?
    var onAutoLock: (() -> Void)?

    static var vaultURL: URL {
        get throws {
            try DatabaseManager.defaultURL().deletingLastPathComponent().appendingPathComponent("vault.json")
        }
    }

    init() {
        vault = (try? Self.vaultURL).flatMap(Vault.load(from:))
    }

    static var biometryAvailable: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
    }

    // MARK: Changing state (AppModel opens and closes the database around these)

    func unlocked(with key: Data) {
        self.key = key
        // After an update from 1.0, or after the fingerprints changed: Touch ID works again from
        // this unlock on.
        if touchIDEnabled, !KeychainKey.touchID.exists { KeychainKey.touchID.save(key) }
    }

    func locked() { key = nil }

    /// A new or changed password. Saves the vault; keeps the key open.
    func setVault(_ vault: Vault, key: Data) throws {
        try vault.save(to: Self.vaultURL)
        self.vault = vault
        self.key = key
        if touchIDEnabled { KeychainKey.touchID.save(key) }
    }

    /// The password was changed on another Mac (same key, new wrapping).
    func adoptVault(_ vault: Vault) {
        guard vault.keyID == self.vault?.keyID else { return }
        try? vault.save(to: Self.vaultURL)
        self.vault = vault
    }

    func removeVault() throws {
        if let url = try? Self.vaultURL { try? FileManager.default.removeItem(at: url) }
        vault = nil
        KeychainKey.touchID.delete()
        touchIDEnabled = false
    }

    func setTouchID(_ on: Bool) {
        touchIDEnabled = on
        if on, let key { KeychainKey.touchID.save(key) } else if !on { KeychainKey.touchID.delete() }
    }

    /// Asks for Touch ID, then reads the key from the keychain.
    func keyWithTouchID() async -> Data? {
        guard touchIDEnabled, vault != nil else { return nil }
        let context = LAContext()
        context.localizedFallbackTitle = "Use Password"
        guard (try? await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                                                 localizedReason: "unlock your notes")) == true else { return nil }
        guard let key = KeychainKey.touchID.load(context: context), Vault.keyID(of: key) == vault?.keyID else { return nil }
        return key
    }

    // MARK: Locking automatically

    func startWatching() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel, .mouseMoved]) { [weak self] event in
            MainActor.assumeIsolated { self?.lastActivity = Date() }
            return event
        }
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.hasPassword, !self.isLocked, self.autoLockMinutes > 0 else { return }
                if Date().timeIntervalSince(self.lastActivity) > Double(self.autoLockMinutes * 60) { self.onAutoLock?() }
            }
        }
        let lockIfWanted: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.lockOnSleep, self.hasPassword, !self.isLocked else { return }
                self.onAutoLock?()
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil,
                                                          queue: .main, using: lockIfWanted)
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsLocked"), object: nil,
                                                            queue: .main, using: lockIfWanted)
    }

    func noteActivity() { lastActivity = Date() }
}
