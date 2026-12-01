import Foundation

extension VoiceConfig {
    /// 初回起動時に config.json として書き出す初期設定
    public static let `default` = VoiceConfig(
        defaultProfileID: "default",
        profiles: [
            StyleProfile(
                id: "default",
                name: "標準",
                instructions: """
                丁寧すぎない自然な文章にする。です・ます調を基本とするが、話者がくだけた口調で話している場合はそれに合わせる。
                """
            ),
            StyleProfile(
                id: "business_chat",
                name: "ビジネスチャット",
                instructions: """
                仕事相手へのチャット(Chatworkなど)。です・ます調で簡潔にまとめる。
                「お世話になっております」などの定型の挨拶は、話者が言った場合だけ入れる。
                二重敬語などの過剰な敬語は避け、読みやすさを優先する。
                """
            ),
            StyleProfile(
                id: "github",
                name: "GitHub",
                instructions: """
                開発者同士のコードレビュー・Issue・Pull Requestへの返信。です・ます調で簡潔にする。
                技術用語・ライブラリ名・コマンド名は英語の正式表記にする。
                ファイル名・メソッド名・コードと判断できる語は `バッククォート` で囲む。
                """
            ),
            StyleProfile(
                id: "casual",
                name: "カジュアル",
                instructions: """
                友人・家族・恋人へのメッセージ(LINEなど)。話者の口調(タメ口・関西弁など)をそのまま残し、敬語に直さない。
                絵文字や顔文字は足さない。
                """
            ),
            StyleProfile(
                id: "ai_agent",
                name: "AIへの指示",
                instructions: """
                AIエージェントやターミナルへの指示文。何をしてほしいかが明確に伝わる文章にする。
                手順や条件が複数ある場合は箇条書きにしてよい。技術用語は英語表記にする。
                """
            ),
        ],
        rules: [
            // ブラウザで開いているサービスは、ウィンドウタイトルで判定する
            ContextRule(profileID: "github", windowTitleContains: ["GitHub"]),
            ContextRule(profileID: "business_chat", windowTitleContains: ["Chatwork"]),
            // デスクトップアプリ
            ContextRule(profileID: "business_chat", appNameContains: ["Chatwork"]),
            ContextRule(profileID: "business_chat", bundleIDs: ["com.tinyspeck.slackmacgap"]),
            ContextRule(profileID: "casual", bundleIDs: ["jp.naver.line.mac", "com.apple.MobileSMS"]),
            ContextRule(
                profileID: "ai_agent",
                appNameContains: ["Terminal", "ターミナル", "iTerm", "Ghostty", "Warp", "cmux", "Cursor", "Claude", "Codex"]
            ),
        ],
        dictionary: [
            DictionaryEntry(written: "Rails", spoken: ["レイルズ", "レールズ"]),
            DictionaryEntry(written: "GitHub", spoken: ["ギットハブ", "ギッドハブ"]),
            DictionaryEntry(written: "Chatwork", spoken: ["チャットワーク"]),
            DictionaryEntry(written: "Firebase", spoken: ["ファイアベース", "ファイヤーベース"]),
            DictionaryEntry(written: "Claude", spoken: ["クロード"]),
            DictionaryEntry(written: "API", spoken: ["エーピーアイ"]),
        ]
    )
}
