import Foundation
import Security

/// Stores the Time Capsule password in the user's login keychain.
enum Keychain {
    private static let service = "Chakana AFP"

    private static func query(host: String, user: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: "\(user)@\(host)"]
    }

    static func password(host: String, user: String) -> String? {
        var query = query(host: host, user: user)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func save(_ password: String, host: String, user: String) -> Bool {
        delete(host: host, user: user)
        var item = query(host: host, user: user)
        item[kSecValueData as String] = Data(password.utf8)
        item[kSecAttrLabel as String] = "Chakana (\(host))"
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    static func delete(host: String, user: String) {
        SecItemDelete(query(host: host, user: user) as CFDictionary)
    }
}
