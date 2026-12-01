import XCTest
@testable import VoiceCore

/// 送ったリクエストを記録し、決まった応答を返す
final class StubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var responseBody = Data()
    nonisolated(unsafe) static var lastRequestBody = Data()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lastRequestBody = request.httpBody ?? Self.read(request.httpBodyStream)
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.responseBody)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func read(_ stream: InputStream?) -> Data {
        guard let stream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }

    static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: config)
    }
}

final class APIRequestTests: XCTestCase {
    func testAnthropicRequestOmitsTemperature() async throws {
        StubURLProtocol.responseBody = Data(#"{"content":[{"type":"thinking","thinking":""},{"type":"text","text":"了解です。"}]}"#.utf8)
        let formatter = AnthropicFormatter(apiKey: "test", session: StubURLProtocol.session())
        let text = try await formatter.format(FormatPrompt(system: "S", user: "U"))
        XCTAssertEqual(text, "了解です。")

        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: StubURLProtocol.lastRequestBody) as? [String: Any])
        XCTAssertNil(body["temperature"])
        XCTAssertEqual(body["model"] as? String, "claude-haiku-5-5")
        XCTAssertEqual(body["system"] as? String, "S")
    }

    func testGPTTranscribeSendsLanguagesArray() async throws {
        StubURLProtocol.responseBody = Data(#"{"text":" 了解です "}"#.utf8)
        let transcriber = OpenAITranscriber(apiKey: "test", session: StubURLProtocol.session())
        let text = try await transcriber.transcribe(audio: Data([0]), filename: "a.m4a", mimeType: "audio/mp4", hints: [])
        XCTAssertEqual(text, "了解です")

        let body = String(decoding: StubURLProtocol.lastRequestBody, as: UTF8.self)
        XCTAssertTrue(body.contains("name=\"languages[]\"\r\n\r\nja\r\n"))
        XCTAssertFalse(body.contains("name=\"language\""))
    }

    func testWhisperSendsSingularLanguage() async throws {
        StubURLProtocol.responseBody = Data(#"{"text":"了解です"}"#.utf8)
        let transcriber = OpenAITranscriber(apiKey: "test", model: "whisper-1", session: StubURLProtocol.session())
        _ = try await transcriber.transcribe(audio: Data([0]), filename: "a.m4a", mimeType: "audio/mp4", hints: [])

        let body = String(decoding: StubURLProtocol.lastRequestBody, as: UTF8.self)
        XCTAssertTrue(body.contains("name=\"language\"\r\n\r\nja\r\n"))
        XCTAssertFalse(body.contains("languages[]"))
    }
}
