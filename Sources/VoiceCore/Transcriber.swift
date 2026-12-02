import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 音声→生テキスト。将来、端末内のWhisperやAppleの音声認識に差し替えられるようにプロトコルにしている
public protocol Transcriber: Sendable {
    /// - Parameter hints: 出てきそうな固有名詞・専門用語(認識精度を上げるためのヒント)
    func transcribe(audio: Data, filename: String, mimeType: String, hints: [String]) async throws -> String
}

/// OpenAIの文字起こしAPI(/v1/audio/transcriptions)
public struct OpenAITranscriber: Transcriber {
    public var apiKey: String
    public var model: String
    public var language: String
    public var endpoint: URL
    public var session: URLSession
    /// 再送時だけ使う新しいセッションの作り方(テストで差し替える)
    public var retrySessionFactory: @Sendable () -> URLSession

    /// 音声データの大きさから秒数を概算するときの、1秒あたりのバイト数(16kHzモノラルAAC。少なめに見積もる)
    static let estimatedBytesPerSecond = 4_000.0

    /// 待ち時間(秒)。max(20, 音声の秒数×0.5 + 10)
    static func timeout(forAudioBytes bytes: Int) -> TimeInterval {
        max(20, Double(bytes) / estimatedBytesPerSecond * 0.5 + 10)
    }

    /// 用語のヒント文(用語がなければ nil)。Koegakiのサーバー経由でも同じ文面を送る
    static func hintPrompt(_ hints: [String]) -> String? {
        let terms = hints.filter { !$0.isEmpty }
        guard !terms.isEmpty else { return nil }
        return "この音声には次の用語が出てくることがあります: " + terms.joined(separator: "、")
    }

    public init(
        apiKey: String,
        model: String = "gpt-transcribe",
        language: String = "ja",
        endpoint: URL = URL(string: "https://api.openai.com/v1/audio/transcriptions")!,
        session: URLSession = .shared,
        retrySessionFactory: @escaping @Sendable () -> URLSession = { URLSession(configuration: .ephemeral) }
    ) {
        self.apiKey = apiKey
        self.model = model
        self.language = language
        self.endpoint = endpoint
        self.session = session
        self.retrySessionFactory = retrySessionFactory
    }

    public func transcribe(audio: Data, filename: String, mimeType: String, hints: [String]) async throws -> String {
        guard !apiKey.isEmpty else { throw VoiceCoreError.missingAPIKey("OpenAI") }

        var form = MultipartForm()
        form.addField("model", model)
        // gpt-transcribe は単数の language の代わりに languages[] を受け取る(両方は送らない)
        if model.hasPrefix("gpt-transcribe") {
            form.addField("languages[]", language)
        } else {
            form.addField("language", language)
        }
        form.addField("response_format", "json")
        if let prompt = Self.hintPrompt(hints) {
            form.addField("prompt", prompt)
        }
        form.addFile("file", filename: filename, mimeType: mimeType, data: audio)

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = Self.timeout(forAudioBytes: audio.count)
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue(form.contentType, forHTTPHeaderField: "Content-Type")
        request.httpBody = form.finalized()

        let data = try await HTTP.send(request, session: session, retrySession: retrySessionFactory)
        struct Response: Decodable { let text: String }
        guard let decoded = try? JSONDecoder().decode(Response.self, from: data) else {
            throw VoiceCoreError.invalidResponse
        }
        return decoded.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
