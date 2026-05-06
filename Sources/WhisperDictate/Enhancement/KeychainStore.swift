import Foundation
import Security

/// Stores per-provider API keys in the user's login keychain. One generic-
/// password entry per provider that needs a key. Account = provider.rawValue.
///
/// ACL is bound to the app's signing identity (the `setup-cert.sh` cert), so
/// items remain readable across rebuilds — same persistence mechanism TCC uses.
enum KeychainStore {
    private static let service = "com.gajewskij.WhisperDictate.enhancement"

    enum KeychainError: Error, LocalizedError {
        case unhandled(OSStatus)

        var errorDescription: String? {
            switch self {
            case .unhandled(let s): return "Keychain error \(s)"
            }
        }
    }

    static func saveAPIKey(_ key: String, for provider: EnhancementProviderKind) throws {
        let account = provider.rawValue
        guard let data = key.data(using: .utf8) else {
            throw KeychainError.unhandled(errSecParam)
        }

        let query: [String: Any] = [
            kSecClass as String:       kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let attrs: [String: Any] = [kSecValueData as String: data]

        let status = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            if addStatus != errSecSuccess { throw KeychainError.unhandled(addStatus) }
        } else if status != errSecSuccess {
            throw KeychainError.unhandled(status)
        }
    }

    static func loadAPIKey(for provider: EnhancementProviderKind) -> String? {
        let query: [String: Any] = [
            kSecClass as String:       kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: provider.rawValue,
            kSecReturnData as String:  true,
            kSecMatchLimit as String:  kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let key = String(data: data, encoding: .utf8) else {
            return nil
        }
        return key
    }

    static func deleteAPIKey(for provider: EnhancementProviderKind) throws {
        let query: [String: Any] = [
            kSecClass as String:       kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: provider.rawValue,
        ]
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            throw KeychainError.unhandled(status)
        }
    }

    static func hasAPIKey(for provider: EnhancementProviderKind) -> Bool {
        loadAPIKey(for: provider) != nil
    }
}
