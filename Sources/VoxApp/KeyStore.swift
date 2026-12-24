import Foundation
import Security

/// An API key, kept in the login keychain.
enum KeyStore: String {
    case sarvam = "sarvam-api-key", elevenLabs = "elevenlabs-api-key"

    private var query: [String: Any] { [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "io.github.wkkny.vox",
        kSecAttrAccount as String: rawValue,
    ] }

    func load() -> String? {
        #if DEBUG
        // A debug build may not read the user's keys without macOS asking them.
        if Rehearsal.isOn { return self == .sarvam ? ProcessInfo.processInfo.environment["SARVAM_API_KEY"] : nil }
        #endif
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data, !data.isEmpty else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    func save(_ key: String) -> Bool {
        let value = [kSecValueData as String: Data(key.utf8)]
        let status = SecItemUpdate(query as CFDictionary, value as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        return SecItemAdd(query.merging(value) { $1 } as CFDictionary, nil) == errSecSuccess
    }

    /// True if the key is gone, including if there was none.
    func delete() -> Bool {
        [errSecSuccess, errSecItemNotFound].contains(SecItemDelete(query as CFDictionary))
    }
}
