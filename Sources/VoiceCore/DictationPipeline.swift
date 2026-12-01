import Foundation

/// 1回の音声入力の結果。履歴(history.jsonl)にもこの形で残す
public struct DictationResult: Codable, Equatable, Sendable {
    public var date: Date
    public var appName: String
    public var profileID: String
    public var profileName: String
    public var rawTranscript: String
    public var formattedText: String
    /// 整形に失敗した場合のエラー。このときは rawTranscript を入力する
    public var formatError: String?
    public var audioSeconds: Double
    public var transcribeSeconds: Double
    public var formatSeconds: Double

    /// 実際に入力する文字列
    public var finalText: String {
        formattedText.isEmpty ? rawTranscript : formattedText
    }
}

/// 文字起こし → 清書 の流れ。OS(AppKit/UIKit)には依存しない
public struct DictationPipeline: Sendable {
    public var transcriber: any Transcriber
    /// nil のときは清書せず、文字起こしをそのまま返す
    public var formatter: (any TextFormatter)?
    public var config: VoiceConfig

    public init(transcriber: any Transcriber, formatter: (any TextFormatter)?, config: VoiceConfig) {
        self.transcriber = transcriber
        self.formatter = formatter
        self.config = config
    }

    public func run(
        audio: Data,
        filename: String,
        mimeType: String,
        audioSeconds: Double,
        context: AppContext
    ) async throws -> DictationResult {
        let profile = ProfileResolver.resolve(context, config: config)

        let t0 = Date()
        let raw = try await transcriber.transcribe(
            audio: audio,
            filename: filename,
            mimeType: mimeType,
            hints: config.dictionary.map(\.written)
        )
        let t1 = Date()

        var formatted = ""
        var formatError: String?
        if let formatter, !raw.isEmpty {
            let prompt = FormatPromptBuilder.build(
                transcript: raw,
                profile: profile,
                dictionary: config.dictionary,
                context: context
            )
            do {
                formatted = try await formatter.format(prompt)
            } catch {
                formatError = error.localizedDescription
            }
        }
        let t2 = Date()

        return DictationResult(
            date: t0,
            appName: context.appName,
            profileID: profile.id,
            profileName: profile.name,
            rawTranscript: raw,
            formattedText: formatted,
            formatError: formatError,
            audioSeconds: audioSeconds,
            transcribeSeconds: t1.timeIntervalSince(t0),
            formatSeconds: t2.timeIntervalSince(t1)
        )
    }
}
