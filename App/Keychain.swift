import Foundation
import Security

enum Keychain {
    /// The device token, one per server origin.
    private static let device = "com.okanetsolutions.briareus.device"

    private static func query(_ origin: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: device,
         kSecAttrAccount as String: origin,
         kSecAttrSynchronizable as String: false]
    }
    /// CarPlay needs the token while the phone is locked after the first unlock.
    private static let accessible = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

    static func read(_ origin: String) throws -> String? {
        var q = query(origin)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data,
              let token = String(data: data, encoding: .utf8) else { throw failure(status) }
        // A token saved before the app ran in a car is moved to the protection the car needs.
        SecItemUpdate(query(origin) as CFDictionary, [kSecAttrAccessible as String: accessible] as CFDictionary)
        return token
    }
    /// The origins holding a token. Only the attributes are read, so a token outlives the defaults that name its origin.
    static func origins() -> [String] {
        var q = query("")
        q.removeValue(forKey: kSecAttrAccount as String)
        q[kSecReturnAttributes as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess,
              let items = result as? [[String: Any]] else { return [] }
        return items.compactMap { $0[kSecAttrAccount as String] as? String }.sorted()
    }
    static func save(_ token: String, origin: String) throws {
        let q = query(origin)
        let attributes: [String: Any] = [kSecValueData as String: Data(token.utf8),
            kSecAttrAccessible as String: accessible]
        let status = SecItemUpdate(q as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            let added = SecItemAdd(q.merging(attributes) { _, new in new } as CFDictionary, nil)
            guard added == errSecSuccess else { throw failure(added) }
        } else if status != errSecSuccess { throw failure(status) }
    }
    static func remove(_ origin: String) throws {
        let status = SecItemDelete(query(origin) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw failure(status) }
    }
    private static func failure(_ status: OSStatus) -> NSError {
        NSError(domain: "Keychain", code: Int(status), userInfo: [NSLocalizedDescriptionKey:
            "Could not access the device token in Keychain (\(status)). Unlock the device and try again."])
    }
}
