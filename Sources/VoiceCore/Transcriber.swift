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

    public init(
        apiKey: String,
        model: String = "gpt-transcribe",
        language: String = "ja",
        endpoint: URL = URL(string: "https://api.openai.com/v1/audio/transcriptions")!,
        session: URLSession = .shared
    ) {
        self.apiKey = apiKey
        self.model = model
        self.language = language
        self.endpoint = endpoint
        self.session = session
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
        let terms = hints.filter { !$0.isEmpty }
        if !terms.isEmpty {
            form.addField("prompt", "この音声には次の用語が出てくることがあります: " + terms.joined(separator: "、"))
        }
        form.addFile("file", filename: filename, mimeType: mimeType, data: audio)

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue(form.contentType, forHTTPHeaderField: "Content-Type")
        request.httpBody = form.finalized()

        let data = try await HTTP.send(request, session: session)
        struct Response: Decodable { let text: String }
        guard let decoded = try? JSONDecoder().decode(Response.self, from: data) else {
            throw VoiceCoreError.invalidResponse
        }
        return decoded.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
