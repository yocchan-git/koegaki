import XCTest
@testable import VoiceCore

final class FormatPromptBuilderTests: XCTestCase {
    func testPromptContainsProfileDictionaryAndTranscript() {
        let profile = StyleProfile(id: "github", name: "GitHub", instructions: "技術用語は英語表記にする。")
        let prompt = FormatPromptBuilder.build(
            transcript: "えーとレイルズのバージョン上げときました",
            profile: profile,
            dictionary: [DictionaryEntry(written: "Rails", spoken: ["レイルズ", "レールズ"]), DictionaryEntry(written: "Vue")],
            context: AppContext(appName: "Google Chrome", bundleID: "com.google.Chrome", windowTitle: "secret-repo · GitHub")
        )
        XCTAssertTrue(prompt.system.contains("技術用語は英語表記にする。"))
        XCTAssertTrue(prompt.system.contains("レイルズ / レールズ → Rails"))
        XCTAssertTrue(prompt.system.contains("- Vue"))
        XCTAssertTrue(prompt.system.contains("入力先のアプリ: Google Chrome"))
        XCTAssertEqual(prompt.user, "<transcript>\nえーとレイルズのバージョン上げときました\n</transcript>")
    }

    func testWindowTitleIsNotSentToLLM() {
        let prompt = FormatPromptBuilder.build(
            transcript: "了解です",
            profile: .fallback,
            dictionary: [],
            context: AppContext(appName: "Chrome", windowTitle: "社外秘プロジェクト")
        )
        XCTAssertFalse(prompt.system.contains("社外秘プロジェクト"))
        XCTAssertFalse(prompt.system.contains("# 用語の表記"))
    }

    func testPromptForbidsAnsweringTheTranscript() {
        let prompt = FormatPromptBuilder.build(transcript: "明日の天気は?", profile: .fallback, dictionary: [], context: AppContext())
        XCTAssertTrue(prompt.system.contains("答えたり実行したりせず"))
    }
}

final class OutputSanitizerTests: XCTestCase {
    func testStripsCodeFence() {
        XCTAssertEqual(OutputSanitizer.clean("```text\n了解です。\n```"), "了解です。")
        XCTAssertEqual(OutputSanitizer.clean("```\n了解です。\n```"), "了解です。")
    }

    func testStripsWrappingKagikakko() {
        XCTAssertEqual(OutputSanitizer.clean("「了解です。」"), "了解です。")
    }

    func testKeepsInnerKagikakko() {
        let text = "「OK」と「NG」を分けてください"
        XCTAssertEqual(OutputSanitizer.clean(text), text)
    }

    func testStripsTranscriptTags() {
        XCTAssertEqual(OutputSanitizer.clean("<transcript>\n了解です。\n</transcript>"), "了解です。")
    }

    func testPlainTextUnchanged() {
        XCTAssertEqual(OutputSanitizer.clean("  明日10時でお願いします。\n"), "明日10時でお願いします。")
    }
}

final class DictationPipelineTests: XCTestCase {
    struct StubTranscriber: Transcriber {
        let text: String
        func transcribe(audio: Data, filename: String, mimeType: String, hints: [String]) async throws -> String { text }
    }
    struct StubFormatter: TextFormatter {
        let result: Result<String, VoiceCoreError>
        func format(_ prompt: FormatPrompt) async throws -> String { try result.get() }
    }

    func testUsesFormattedText() async throws {
        let pipeline = DictationPipeline(
            transcriber: StubTranscriber(text: "えーと了解です"),
            formatter: StubFormatter(result: .success("了解です。")),
            config: .default
        )
        let r = try await pipeline.run(audio: Data(), filename: "a.m4a", mimeType: "audio/mp4", audioSeconds: 1, context: AppContext(appName: "LINE", bundleID: "jp.naver.line.mac"))
        XCTAssertEqual(r.finalText, "了解です。")
        XCTAssertEqual(r.profileID, "casual")
        XCTAssertNil(r.formatError)
    }

    func testFallsBackToRawTranscriptWhenFormattingFails() async throws {
        let pipeline = DictationPipeline(
            transcriber: StubTranscriber(text: "えーと了解です"),
            formatter: StubFormatter(result: .failure(.invalidResponse)),
            config: .default
        )
        let r = try await pipeline.run(audio: Data(), filename: "a.m4a", mimeType: "audio/mp4", audioSeconds: 1, context: AppContext())
        XCTAssertEqual(r.finalText, "えーと了解です")
        XCTAssertNotNil(r.formatError)
    }

    func testWithoutFormatterReturnsRaw() async throws {
        let pipeline = DictationPipeline(transcriber: StubTranscriber(text: "テスト"), formatter: nil, config: .default)
        let r = try await pipeline.run(audio: Data(), filename: "a.m4a", mimeType: "audio/mp4", audioSeconds: 1, context: AppContext())
        XCTAssertEqual(r.finalText, "テスト")
    }
}
