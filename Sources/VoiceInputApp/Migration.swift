import Foundation

/// VoiceInput から Koegaki への引き継ぎ。起動時に一度だけ呼ぶ。
/// 何度呼んでも安全で、失敗しても落ちない(ユーザーのファイルは上書きしない)。
@MainActor
enum Migration {
    static let legacyBundleID = "com.voiceinput.mac"
    static let legacyDirectoryName = "VoiceInput"

    private static var done = false

    static func runOnce() {
        guard !done else { return }
        done = true
        KeychainStore.migrateLegacyService()
        migrateSupportDirectory()
        migrateUserDefaults()
    }

    /// 新しいフォルダがなく、古いフォルダがあるときだけ、フォルダごと移動する
    private static func migrateSupportDirectory() {
        let fm = FileManager.default
        let base = ConfigStore.baseDirectory
        let old = base.appendingPathComponent(legacyDirectoryName, isDirectory: true)
        let new = base.appendingPathComponent("Koegaki", isDirectory: true)
        guard !fm.fileExists(atPath: new.path), fm.fileExists(atPath: old.path) else { return }
        try? fm.moveItem(at: old, to: new)
    }

    /// 旧バンドルIDのドメインから、新しいほうに未設定のキーだけコピーする
    private static func migrateUserDefaults() {
        guard let legacy = UserDefaults(suiteName: legacyBundleID) else { return }
        let current = UserDefaults.standard
        for key in Prefs.Key.all where current.object(forKey: key) == nil {
            if let value = legacy.object(forKey: key) {
                current.set(value, forKey: key)
            }
        }
    }
}
