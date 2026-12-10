import Foundation
import Security

/// Per-profile API keys. Device-only, so they never reach backups or iCloud.
enum Keychain {
    private static let service = "hermes.api-key"
    /// Lets the share extension send to a bot without its own pairing.
    private static let sharedGroup = AppIdentity.keychainGroup
    /// Keys already read, since each read is a trip to another process and the app asks for a key every
    /// time it talks to the Mac, which is every few seconds.
    private static let known = KeyCache()

    private final class KeyCache: @unchecked Sendable {
        private let lock = NSLock()
        private var keys: [String: String] = [:]

        subscript(account: String) -> String? {
            get { lock.withLock { keys[account] } }
            set { lock.withLock { keys[account] = newValue } }
        }
    }

    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    @discardableResult
    static func save(_ value: String, account: String) -> Bool {
        SecItemDelete(query(account) as CFDictionary)
        var item = query(account)
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        var shared = item
        shared[kSecAttrAccessGroup as String] = sharedGroup
        // Unsigned simulator builds have no access groups, so fall back to the app's own.
        let saved = SecItemAdd(shared as CFDictionary, nil) == errSecSuccess
            || SecItemAdd(item as CFDictionary, nil) == errSecSuccess
        known[account] = saved ? value : nil
        return saved
    }

    static func read(account: String) -> String? {
        if let key = known[account] { return key }
        var item = query(account)
        item[kSecReturnData as String] = true
        item[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, let key = String(data: data, encoding: .utf8) else { return nil }
        known[account] = key
        return key
    }

    /// A key of this device's own, which the bridge checks and can take away without touching any other
    /// device. With one, the device holds no profile keys at all.
    static let deviceAccount = "hermit.device-key"
    static var deviceKey: String? {
        #if DEBUG
        // HERMES_DEVICE_KEY stands in for a device's own key, against a test bridge that knows it.
        if let key = ProcessInfo.processInfo.environment["HERMES_DEVICE_KEY"] { return key }
        #endif
        return read(account: deviceAccount)
    }

    static func delete(account: String) {
        known[account] = nil
        SecItemDelete(query(account) as CFDictionary)
    }
}
