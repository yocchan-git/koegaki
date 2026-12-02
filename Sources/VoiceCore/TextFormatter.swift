import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 生テキスト→清書済みテキスト
public protocol TextFormatter: Sendable {
    func format(_ prompt: FormatPrompt) async throws -> String
}

/// AnthropicのMessages APIで清書する
public struct AnthropicFormatter: TextFormatter {
    public var apiKey: String
    public var model: String
    public var maxTokens: Int
    public var endpoint: URL
    public var session: URLSession

    public init(
        apiKey: String,
        model: String = "claude-haiku-5-5",
        maxTokens: Int = 8192,
        endpoint: URL = URL(string: "https://api.anthropic.com/v1/messages")!,
        session: URLSession = .shared
    ) {
        self.apiKey = apiKey
        self.model = model
        self.maxTokens = maxTokens
        self.endpoint = endpoint
        self.session = session
    }

    public func format(_ prompt: FormatPrompt) async throws -> String {
        guard !apiKey.isEmpty else { throw VoiceCoreError.missingAPIKey("Anthropic") }

        struct Message: Encodable { let role: String; let content: String }
        // temperature は送らない。Claude Haiku 5.5 以降は既定値以外を送ると400になる
        struct Body: Encodable {
            let model: String
            let max_tokens: Int
            let system: String
            let messages: [Message]
        }
        let body = Body(
            model: model,
            max_tokens: maxTokens,
            system: prompt.system,
            messages: [Message(role: "user", content: prompt.user)]
        )

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)

        let data = try await HTTP.send(request, session: session)
        struct Response: Decodable {
            struct Block: Decodable { let type: String; let text: String? }
            let content: [Block]
            let stop_reason: String?
        }
        guard let decoded = try? JSONDecoder().decode(Response.self, from: data) else {
            throw VoiceCoreError.invalidResponse
        }
        if decoded.stop_reason == "max_tokens" { throw VoiceCoreError.formatTruncated }
        let text = decoded.content.compactMap { $0.type == "text" ? $0.text : nil }.joined()
        return OutputSanitizer.clean(text)
    }
}
