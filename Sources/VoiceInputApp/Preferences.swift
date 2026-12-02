import Foundation
import VoiceCore

/// UserDefaultsに保存する設定(秘密でない値だけ)
enum Prefs {
    enum Key {
        static let transcribeModel = "transcribeModel"
        static let formatModel = "formatModel"
        static let formattingEnabled = "formattingEnabled"
        static let restoreClipboard = "restoreClipboard"

        static let all = [transcribeModel, formatModel, formattingEnabled, restoreClipboard]
    }

    static let defaultTranscribeModel = "gpt-transcribe"
    static let defaultFormatModel = "claude-haiku-5-5"

    private static var defaults: UserDefaults { .standard }

    static var transcribeModel: String {
        nonEmpty(defaults.string(forKey: Key.transcribeModel)) ?? defaultTranscribeModel
    }

    static var formatModel: String {
        nonEmpty(defaults.string(forKey: Key.formatModel)) ?? defaultFormatModel
    }

    static var formattingEnabled: Bool {
        defaults.object(forKey: Key.formattingEnabled) as? Bool ?? true
    }

    static var restoreClipboard: Bool {
        defaults.object(forKey: Key.restoreClipboard) as? Bool ?? true
    }

    private static func nonEmpty(_ s: String?) -> String? {
        guard let s = s?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return s
    }
}

/// 文体・ルール・辞書(config.json)と履歴の置き場所
/// ~/Library/Application Support/Koegaki/
enum ConfigStore {
    static var baseDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }

    static var directory: URL {
        let dir = baseDirectory.appendingPathComponent("Koegaki", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var configURL: URL { directory.appendingPathComponent("config.json") }
    static var historyURL: URL { directory.appendingPathComponent("history.jsonl") }

    /// config.json を読む。なければ初期設定を書き出す。
    /// 壊れている場合は初期設定で動かし、エラーをメニューに出す(ファイルは上書きしない)。
    static func loadOrCreate() -> (config: VoiceConfig, error: String?) {
        let url = configURL
        if let data = try? Data(contentsOf: url) {
            do {
                return (try VoiceConfig.decode(from: data), nil)
            } catch {
                return (.default, "config.json を読み込めませんでした: \(error.localizedDescription)")
            }
        }
        do {
            try VoiceConfig.default.encodedJSON().write(to: url)
        } catch {
            return (.default, "config.json を作成できませんでした: \(error.localizedDescription)")
        }
        return (.default, nil)
    }
}
