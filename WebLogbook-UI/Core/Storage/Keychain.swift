import Foundation
import Security

/// Stockage minimal de secrets (jeton, mot de passe) dans le Keychain.
/// Accessible uniquement appareil déverrouillé, jamais sauvegardé vers un autre appareil.
enum Keychain {
    private static let service = "com.tollet.WebLogbook-UI"

    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func set(_ value: String, for account: String) {
        let data = Data(value.utf8)
        var q = query(account)
        let status: OSStatus
        if SecItemCopyMatching(q as CFDictionary, nil) == errSecSuccess {
            status = SecItemUpdate(q as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        } else {
            q[kSecValueData as String] = data
            q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(q as CFDictionary, nil)
        }
        #if DEBUG
        if status != errSecSuccess { print("⚠️ Keychain: écriture de « \(account) » impossible (OSStatus \(status))") }
        #endif
    }

    static func get(_ account: String) -> String? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func remove(_ account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }
}
