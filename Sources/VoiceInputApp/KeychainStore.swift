import Foundation
import Security

/// APIキーはキーチェーンにだけ保存する(UserDefaultsやファイルには書かない)
enum KeychainStore {
    enum Key: String {
        case openAI = "openai-api-key"
        case anthropic = "anthropic-api-key"
        /// Koegakiのサーバー用の端末トークン(APIキーと同じ扱い)
        case deviceToken = "koegaki-device-token"
    }

    private static let service = "Koegaki"
    /// 旧名(VoiceInput)のサービス名。移行元としてだけ使う
    static let legacyService = "VoiceInput"

    private static func baseQuery(_ key: Key, service: String = service) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
        ]
    }

    static func get(_ key: Key) -> String? {
        get(key, service: service)
    }

    private static func get(_ key: Key, service: String) -> String? {
        var query = baseQuery(key, service: service)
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

    /// 旧サービス(VoiceInput)の値を新サービス(Koegaki)へ移す。
    /// 新しいほうに値がなく、古いほうにある場合だけ、コピーできたら古いほうを削除する。値は返さない・出力しない。
    static func migrateLegacyService() {
        for key in [Key.openAI, Key.anthropic] {
            guard get(key, service: service) == nil,
                  let legacy = get(key, service: legacyService)
            else { continue }
            var attributes = baseQuery(key)
            attributes[kSecValueData as String] = Data(legacy.utf8)
            if SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess {
                SecItemDelete(baseQuery(key, service: legacyService) as CFDictionary)
            }
        }
    }
}
