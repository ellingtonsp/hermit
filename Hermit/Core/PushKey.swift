import CryptoKit
import Foundation
import Security

/// The key notifications are sealed with on the Mac and opened with here, so the push relay and Apple
/// only see "New message". The notification extension reads it from the shared keychain.
enum PushKey {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "hermit.pushkey",
         kSecAttrAccount as String: "key",
         kSecAttrAccessGroup as String: AppIdentity.keychainGroup]
    }

    static func base64() -> String {
        var found: AnyObject?
        var read = query
        read[kSecReturnData as String] = true
        if SecItemCopyMatching(read as CFDictionary, &found) == errSecSuccess, let data = found as? Data {
            return data.base64EncodedString()
        }
        let key = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        var add = query
        add[kSecValueData as String] = key
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
        return key.base64EncodedString()
    }
}
