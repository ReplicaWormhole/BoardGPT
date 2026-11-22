import Foundation
import Security

struct ResOSPairing: Codable {
    let origin: String
    let token: String

    private static var query: [String: Any] {
        var account = "ResOS pairing"
        #if DEBUG
        if let namespace = ProcessInfo.processInfo.environment["BOARDGPT_INK_TEST_NAMESPACE"] {
            account += " (\(namespace))"
        }
        #endif
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Bundle.main.bundleIdentifier ?? "BoardGPT",
            kSecAttrAccount as String: account
        ]
    }

    static func load() throws -> Self? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else {
            throw StorageError("BoardGPT couldn’t read the saved pairing from Keychain.")
        }
        return try JSONDecoder().decode(Self.self, from: data)
    }

    func save() throws {
        let data = try JSONEncoder().encode(self)
        let attributes = [kSecValueData as String: data]
        let query = Self.query
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw StorageError("BoardGPT couldn’t save the pairing to Keychain.")
        }
    }

    static func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw StorageError("BoardGPT couldn’t remove the pairing from Keychain.")
        }
    }

    private struct StorageError: LocalizedError {
        let errorDescription: String?

        init(_ message: String) { errorDescription = message }
    }
}
