import Foundation
import Security

protocol VaultCredentialStoring: Sendable {
    func load() -> VaultCredentials?
    func save(_ credentials: VaultCredentials) throws
    func delete() throws
}

/// Keeps the account in the Keychain of this device only, without iCloud sync or backup to another device.
struct VaultCredentialStore: VaultCredentialStoring {
    var service = "ApricotPlayer.AudioVault"

    private var query: [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: "account",
            kSecAttrSynchronizable: false
        ]
    }

    func load() -> VaultCredentials? {
        var request = query
        request[kSecReturnData] = true
        request[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(VaultCredentials.self, from: data)
    }

    func save(_ credentials: VaultCredentials) throws {
        let values: [CFString: Any] = [
            kSecValueData: try JSONEncoder().encode(credentials),
            kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        var status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            let item = query.merging(values) { _, new in new }
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw VaultError.keychain }
    }

    func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw VaultError.keychain }
    }
}
