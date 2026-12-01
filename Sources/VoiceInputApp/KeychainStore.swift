import Foundation
import Security

/// APIキーはキーチェーンにだけ保存する(UserDefaultsやファイルには書かない)
enum KeychainStore {
    enum Key: String {
        case openAI = "openai-api-key"
        case anthropic = "anthropic-api-key"
    }

    private static let service = "VoiceInput"

    private static func baseQuery(_ key: Key) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
        ]
    }

    static func get(_ key: Key) -> String? {
        var query = baseQuery(key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func set(_ value: String, for key: Key) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        SecItemDelete(baseQuery(key) as CFDictionary)
        guard !trimmed.isEmpty else { return true }

        var attributes = baseQuery(key)
        attributes[kSecValueData as String] = Data(trimmed.utf8)
        return SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess
    }
}
