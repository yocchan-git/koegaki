import Foundation

/// 音声入力を開始した時点で、入力先として前面にあったアプリの情報
public struct AppContext: Equatable, Sendable {
    public var appName: String
    public var bundleID: String
    public var windowTitle: String

    public init(appName: String = "", bundleID: String = "", windowTitle: String = "") {
        self.appName = appName
        self.bundleID = bundleID
        self.windowTitle = windowTitle
    }
}

/// 送り先ごとの文体
public struct StyleProfile: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// LLMに渡す文体の指示(日本語)
    public var instructions: String

    public init(id: String, name: String, instructions: String) {
        self.id = id
        self.name = name
        self.instructions = instructions
    }

    public static let fallback = StyleProfile(
        id: "default",
        name: "標準",
        instructions: "丁寧すぎない自然な文章にする。"
    )
}

/// 入力先アプリから文体を選ぶルール。
/// 空でない条件はすべて満たす必要がある(各条件の中はどれか1つに当たればよい)。
/// 条件がすべて空のルールはどこにもマッチしない。
public struct ContextRule: Codable, Equatable, Sendable {
    public var profileID: String
    /// アプリ名の部分一致(大文字小文字を区別しない)
    public var appNameContains: [String]
    /// バンドルIDの完全一致(大文字小文字を区別しない)
    public var bundleIDs: [String]
    /// ウィンドウタイトルの部分一致。ブラウザで開いているサービスの判定に使う
    public var windowTitleContains: [String]

    public init(
        profileID: String,
        appNameContains: [String] = [],
        bundleIDs: [String] = [],
        windowTitleContains: [String] = []
    ) {
        self.profileID = profileID
        self.appNameContains = appNameContains
        self.bundleIDs = bundleIDs
        self.windowTitleContains = windowTitleContains
    }

    enum CodingKeys: String, CodingKey {
        case profileID, appNameContains, bundleIDs, windowTitleContains
    }

    // 設定ファイルを手で書くとき、使わない条件を省略できるようにする
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        profileID = try c.decode(String.self, forKey: .profileID)
        appNameContains = try c.decodeIfPresent([String].self, forKey: .appNameContains) ?? []
        bundleIDs = try c.decodeIfPresent([String].self, forKey: .bundleIDs) ?? []
        windowTitleContains = try c.decodeIfPresent([String].self, forKey: .windowTitleContains) ?? []
    }
}

/// 用語の表記ゆれを統一するための辞書エントリ
public struct DictionaryEntry: Codable, Equatable, Sendable {
    /// 正しい表記(例: "Rails")
    public var written: String
    /// 話し言葉・誤認識されがちな形(例: ["レイルズ", "レールズ"])
    public var spoken: [String]

    public init(written: String, spoken: [String] = []) {
        self.written = written
        self.spoken = spoken
    }

    enum CodingKeys: String, CodingKey { case written, spoken }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        written = try c.decode(String.self, forKey: .written)
        spoken = try c.decodeIfPresent([String].self, forKey: .spoken) ?? []
    }
}

/// ユーザーが編集できる設定一式(config.json)
public struct VoiceConfig: Codable, Equatable, Sendable {
    public var defaultProfileID: String
    public var profiles: [StyleProfile]
    /// 上から順に評価し、最初にマッチしたものを使う
    public var rules: [ContextRule]
    public var dictionary: [DictionaryEntry]

    public init(
        defaultProfileID: String,
        profiles: [StyleProfile],
        rules: [ContextRule],
        dictionary: [DictionaryEntry]
    ) {
        self.defaultProfileID = defaultProfileID
        self.profiles = profiles
        self.rules = rules
        self.dictionary = dictionary
    }

    public static func decode(from data: Data) throws -> VoiceConfig {
        try JSONDecoder().decode(VoiceConfig.self, from: data)
    }

    public func encodedJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}
