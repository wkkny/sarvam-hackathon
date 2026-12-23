import Foundation
import Security

/// The Sarvam API key, kept in the login keychain.
enum KeyStore {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "io.github.wkkny.vox",
        kSecAttrAccount as String: "sarvam-api-key",
    ]

    static func load() -> String? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data, !data.isEmpty else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    static func save(_ key: String) -> Bool {
        let value = [kSecValueData as String: Data(key.utf8)]
        let status = SecItemUpdate(query as CFDictionary, value as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        return SecItemAdd(query.merging(value) { $1 } as CFDictionary, nil) == errSecSuccess
    }

    /// True if the key is gone, including if there was none.
    static func delete() -> Bool {
        [errSecSuccess, errSecItemNotFound].contains(SecItemDelete(query as CFDictionary))
    }
}
