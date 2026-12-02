import XCTest
@testable import VoiceCore

/// 送ったリクエストを記録し、決まった応答を返す
final class StubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var responseBody = Data()
    nonisolated(unsafe) static var lastRequestBody = Data()
    /// 先頭から順に使う応答。空なら responseBody を200で返す
    nonisolated(unsafe) static var steps: [Step] = []
    nonisolated(unsafe) static var requestCount = 0
    nonisolated(unsafe) static var lastRequest: URLRequest?

    enum Step {
        case fail(URLError.Code)
        case status(Int, Data)
    }

    static func reset() {
        steps = []
        requestCount = 0
        responseBody = Data()
        lastRequestBody = Data()
        lastRequest = nil
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lastRequestBody = request.httpBody ?? Self.read(request.httpBodyStream)
        Self.requestCount += 1
        Self.lastRequest = request
        var status = 200
        var body = Self.responseBody
        if !Self.steps.isEmpty {
            switch Self.steps.removeFirst() {
            case .fail(let code):
                client?.urlProtocol(self, didFailWithError: URLError(code))
                return
            case .status(let code, let data):
                status = code
                body = data
            }
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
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
        StubURLProtocol.reset()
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
        StubURLProtocol.reset()
        StubURLProtocol.responseBody = Data(#"{"text":" 了解です "}"#.utf8)
        let transcriber = OpenAITranscriber(apiKey: "test", session: StubURLProtocol.session())
        let text = try await transcriber.transcribe(audio: Data([0]), filename: "a.m4a", mimeType: "audio/mp4", hints: [])
        XCTAssertEqual(text, "了解です")

        let body = String(decoding: StubURLProtocol.lastRequestBody, as: UTF8.self)
        XCTAssertTrue(body.contains("name=\"languages[]\"\r\n\r\nja\r\n"))
        XCTAssertFalse(body.contains("name=\"language\""))
    }

    func testWhisperSendsSingularLanguage() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.responseBody = Data(#"{"text":"了解です"}"#.utf8)
        let transcriber = OpenAITranscriber(apiKey: "test", model: "whisper-1", session: StubURLProtocol.session())
        _ = try await transcriber.transcribe(audio: Data([0]), filename: "a.m4a", mimeType: "audio/mp4", hints: [])

        let body = String(decoding: StubURLProtocol.lastRequestBody, as: UTF8.self)
        XCTAssertTrue(body.contains("name=\"language\"\r\n\r\nja\r\n"))
        XCTAssertFalse(body.contains("languages[]"))
    }

    func testTranscribeRetriesOnceAfterTimeout() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.steps = [.fail(.timedOut), .status(200, Data(#"{"text":"了解です"}"#.utf8))]
        let transcriber = OpenAITranscriber(
            apiKey: "test",
            session: StubURLProtocol.session(),
            retrySessionFactory: { StubURLProtocol.session() }
        )
        let text = try await transcriber.transcribe(audio: Data([0]), filename: "a.m4a", mimeType: "audio/mp4", hints: [])
        XCTAssertEqual(text, "了解です")
        XCTAssertEqual(StubURLProtocol.requestCount, 2)
    }

    func testTranscribeDoesNotRetryMoreThanOnce() async {
        StubURLProtocol.reset()
        StubURLProtocol.steps = [.fail(.timedOut), .fail(.timedOut), .status(200, Data(#"{"text":"x"}"#.utf8))]
        let transcriber = OpenAITranscriber(
            apiKey: "test",
            session: StubURLProtocol.session(),
            retrySessionFactory: { StubURLProtocol.session() }
        )
        do {
            _ = try await transcriber.transcribe(audio: Data([0]), filename: "a.m4a", mimeType: "audio/mp4", hints: [])
            XCTFail("2回失敗したらエラーになるはず")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .timedOut)
        }
        XCTAssertEqual(StubURLProtocol.requestCount, 2)
    }

    func testTranscribeDoesNotRetryOn401() async {
        StubURLProtocol.reset()
        StubURLProtocol.steps = [.status(401, Data(#"{"error":"unauthorized"}"#.utf8)), .status(200, Data(#"{"text":"x"}"#.utf8))]
        let transcriber = OpenAITranscriber(
            apiKey: "test",
            session: StubURLProtocol.session(),
            retrySessionFactory: { StubURLProtocol.session() }
        )
        do {
            _ = try await transcriber.transcribe(audio: Data([0]), filename: "a.m4a", mimeType: "audio/mp4", hints: [])
            XCTFail("401はエラーになるはず")
        } catch {
            guard case .http(let status, _)? = error as? VoiceCoreError else { return XCTFail("想定外のエラー: \(error)") }
            XCTAssertEqual(status, 401)
        }
        XCTAssertEqual(StubURLProtocol.requestCount, 1)
    }

    func testTranscribeTimeoutScalesWithAudioSize() {
        XCTAssertEqual(OpenAITranscriber.timeout(forAudioBytes: 1_000), 20)
        // 4000バイト/秒 → 240秒の音声 = 960,000バイト → 240×0.5+10 = 130秒
        XCTAssertEqual(OpenAITranscriber.timeout(forAudioBytes: 960_000), 130, accuracy: 0.01)
    }

    func testFormatterThrowsWhenTruncatedByMaxTokens() async {
        StubURLProtocol.reset()
        StubURLProtocol.responseBody = Data(#"{"content":[{"type":"text","text":"途中まで"}],"stop_reason":"max_tokens"}"#.utf8)
        let formatter = AnthropicFormatter(apiKey: "test", session: StubURLProtocol.session())
        do {
            _ = try await formatter.format(FormatPrompt(system: "S", user: "U"))
            XCTFail("max_tokensはエラーになるはず")
        } catch {
            XCTAssertEqual(error as? VoiceCoreError, .formatTruncated)
        }
    }

    func testFormatterReturnsTextOnEndTurn() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.responseBody = Data(#"{"content":[{"type":"text","text":"了解です。"}],"stop_reason":"end_turn"}"#.utf8)
        let formatter = AnthropicFormatter(apiKey: "test", session: StubURLProtocol.session())
        let text = try await formatter.format(FormatPrompt(system: "S", user: "U"))
        XCTAssertEqual(text, "了解です。")
        XCTAssertEqual(try XCTUnwrap(JSONSerialization.jsonObject(with: StubURLProtocol.lastRequestBody) as? [String: Any])["max_tokens"] as? Int, 8192)
    }
}
