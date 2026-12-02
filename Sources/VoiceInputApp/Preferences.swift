import Foundation
import VoiceCore

/// UserDefaultsに保存する設定(秘密でない値だけ)
enum Prefs {
    enum Key {
        static let transcribeModel = "transcribeModel"
        static let formatModel = "formatModel"
        static let formattingEnabled = "formattingEnabled"
        static let restoreClipboard = "restoreClipboard"
        static let backend = "backend"
        static let serverURLOverride = "serverURLOverride"
        static let activationState = "activationState"
        static let activationStateCreatedAt = "activationStateCreatedAt"
        static let onboardingCompleted = "onboardingCompleted"
        static let recordingKey = "recordingKey"

        static let all = [transcribeModel, formatModel, formattingEnabled, restoreClipboard]
    }

    static let defaultTranscribeModel = "gpt-transcribe"
    static let defaultFormatModel = "claude-haiku-5-5"

    /// 使い方。koegaki: Koegakiのサーバー経由(既定) / ownKeys: 自分のAPIキーで直接
    enum Backend: String {
        case koegaki
        case ownKeys
    }

    static let defaultBackend = Backend.koegaki

    /// 長押しで録音するキー(右側の修飾キー)
    enum RecordingKey: String, CaseIterable {
        case rightCommand
        case rightOption

        /// 画面に出す表記(例: 右⌘)
        var label: String {
            switch self {
            case .rightCommand: return "右⌘"
            case .rightOption: return "右⌥"
            }
        }
    }

    static let defaultRecordingKey = RecordingKey.rightCommand
    /// 仮のURL。公開時に Info.plist の KoegakiServerURL で差し替える
    static let fallbackServerURL = "https://koegaki.example.workers.dev"

    private static var defaults: UserDefaults { .standard }

    static var backend: Backend {
        get { Backend(rawValue: defaults.string(forKey: Key.backend) ?? "") ?? defaultBackend }
        set { defaults.set(newValue.rawValue, forKey: Key.backend) }
    }

    static var recordingKey: RecordingKey {
        get { RecordingKey(rawValue: defaults.string(forKey: Key.recordingKey) ?? "") ?? defaultRecordingKey }
        set { defaults.set(newValue.rawValue, forKey: Key.recordingKey) }
    }

    /// 初回オンボーディングを終えたか
    static var onboardingCompleted: Bool {
        get { defaults.bool(forKey: Key.onboardingCompleted) }
        set { defaults.set(newValue, forKey: Key.onboardingCompleted) }
    }

    /// サーバーのURL。開発用の serverURLOverride があれば優先する
    /// (トークンの送り先になるので、overrideは https か、ローカルの http だけ受け付ける)
    static var serverURL: URL {
        if let text = nonEmpty(defaults.string(forKey: Key.serverURLOverride)),
           let url = URL(string: text), isAllowedServerURL(url) {
            return url
        }
        if let text = nonEmpty(Bundle.main.object(forInfoDictionaryKey: "KoegakiServerURL") as? String),
           let url = URL(string: text), url.scheme != nil {
            return url
        }
        return URL(string: fallbackServerURL)!
    }

    /// 決済の開始時に作った state(照合待ち)。再起動をまたいで残す。秘密ではないが使い捨て
    static var pendingActivation: ActivationChallenge? {
        get {
            guard let state = defaults.string(forKey: Key.activationState),
                  let created = defaults.object(forKey: Key.activationStateCreatedAt) as? Double
            else { return nil }
            return ActivationChallenge(state: state, createdAt: Date(timeIntervalSince1970: created))
        }
        set {
            if let newValue {
                defaults.set(newValue.state, forKey: Key.activationState)
                defaults.set(newValue.createdAt.timeIntervalSince1970, forKey: Key.activationStateCreatedAt)
            } else {
                defaults.removeObject(forKey: Key.activationState)
                defaults.removeObject(forKey: Key.activationStateCreatedAt)
            }
        }
    }

    private static func isAllowedServerURL(_ url: URL) -> Bool {
        switch url.scheme {
        case "https": return url.host != nil
        case "http": return ["localhost", "127.0.0.1", "::1", "[::1]"].contains(url.host ?? "")
        default: return false
        }
    }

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
