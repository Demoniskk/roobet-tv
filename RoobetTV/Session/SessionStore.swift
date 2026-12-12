import Foundation
import Security

/// Keeps the Roobet login between launches. Cookies are credentials, so they go in the Keychain.
struct SessionStore {
    var service = "RoobetTV.session"

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: "cookies"]
    }

    @discardableResult
    func save(_ cookies: [HTTPCookie]) -> Bool {
        guard let data = try? NSKeyedArchiver.archivedData(withRootObject: cookies, requiringSecureCoding: false) else { return false }
        let update = [kSecValueData as String: data]
        var status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        if status != errSecSuccess { NSLog("[Session] Keychain save failed: %d", status) }
        return status == errSecSuccess
    }

    func load() -> [HTTPCookie] {
        var request = query
        request[kSecReturnData as String] = true
        var result: AnyObject?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return [] }
        let cookies = try? NSKeyedUnarchiver.unarchivedObject(ofClasses: [NSArray.self, HTTPCookie.self], from: data) as? [HTTPCookie]
        return (cookies ?? []).filter { $0.expiresDate.map { $0 > .now } ?? true }
    }
}
