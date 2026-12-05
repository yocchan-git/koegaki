import XCTest
@testable import VoiceCore

final class KoegakiTests: XCTestCase {
    private let base = URL(string: "http://localhost:8787")!
    private let secretToken = "tok_SECRET_1234567890"

    private func transcriber() -> KoegakiTranscriber {
        KoegakiTranscriber(
            baseURL: base,
            token: secretToken,
            session: StubURLProtocol.session(),
            retrySessionFactory: { StubURLProtocol.session() }
        )
    }

    private func transcribe(_ t: KoegakiTranscriber, hints: [String] = []) async throws -> String {
        try await t.transcribe(audio: Data([1, 2, 3]), filename: "speech.m4a", mimeType: "audio/mp4", hints: hints)
    }

    func testTranscribeSendsBearerAndOnlyFileAndPrompt() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.responseBody = Data(#"{"text":" 了解です "}"#.utf8)
        let text = try await transcribe(transcriber(), hints: ["Rails", "Koegaki"])
        XCTAssertEqual(text, "了解です")

        let request = try XCTUnwrap(StubURLProtocol.lastRequest)
        XCTAssertEqual(request.url?.path, "/v1/transcribe")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer \(secretToken)")

        let body = String(decoding: StubURLProtocol.lastRequestBody, as: UTF8.self)
        XCTAssertTrue(body.contains("name=\"file\"; filename=\"speech.m4a\""))
        XCTAssertTrue(body.contains("Content-Type: audio/mp4"))
        XCTAssertTrue(body.contains("name=\"prompt\"\r\n\r\nこの音声には次の用語が出てくることがあります: Rails、Koegaki\r\n"))
        XCTAssertFalse(body.contains("name=\"model\""))
        XCTAssertFalse(body.contains("name=\"language"))
        XCTAssertFalse(body.contains("response_format"))
    }

    func testTranscribeOmitsPromptWithoutHints() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.responseBody = Data(#"{"text":"x"}"#.utf8)
        _ = try await transcribe(transcriber())
        let body = String(decoding: StubURLProtocol.lastRequestBody, as: UTF8.self)
        XCTAssertFalse(body.contains("name=\"prompt\""))
    }

    func testTranscribeRetriesOnceAfterConnectionFailure() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.steps = [.fail(.networkConnectionLost), .status(200, Data(#"{"text":"了解です"}"#.utf8))]
        let text = try await transcribe(transcriber())
        XCTAssertEqual(text, "了解です")
        XCTAssertEqual(StubURLProtocol.requestCount, 2)
    }

    func testTranscribeDoesNotRetryServerError() async {
        StubURLProtocol.reset()
        StubURLProtocol.steps = [.status(502, Data(#"{"error":"upstream_error"}"#.utf8)), .status(200, Data(#"{"text":"x"}"#.utf8))]
        do {
            _ = try await transcribe(transcriber())
            XCTFail("502はエラーになるはず")
        } catch {
            XCTAssertEqual(error as? VoiceCoreError, .serviceError(code: "upstream_error", resetsAt: nil))
        }
        XCTAssertEqual(StubURLProtocol.requestCount, 1)
    }

    func testEmptyTokenFailsWithoutRequest() async {
        StubURLProtocol.reset()
        let t = KoegakiTranscriber(baseURL: base, token: "", session: StubURLProtocol.session())
        do {
            _ = try await transcribe(t)
            XCTFail("トークンなしはエラーになるはず")
        } catch {
            XCTAssertEqual(error as? VoiceCoreError, .serviceError(code: "unauthorized", resetsAt: nil))
        }
        XCTAssertEqual(StubURLProtocol.requestCount, 0)
    }

    func testFormatterSendsSystemAndUser() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.responseBody = Data(#"{"text":"了解です。","truncated":false}"#.utf8)
        let formatter = KoegakiFormatter(baseURL: base, token: secretToken, session: StubURLProtocol.session())
        let text = try await formatter.format(FormatPrompt(system: "S", user: "U"))
        XCTAssertEqual(text, "了解です。")

        let request = try XCTUnwrap(StubURLProtocol.lastRequest)
        XCTAssertEqual(request.url?.path, "/v1/format")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer \(secretToken)")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: StubURLProtocol.lastRequestBody) as? [String: String])
        XCTAssertEqual(body, ["system": "S", "user": "U"])
    }

    func testFormatterThrowsWhenTruncated() async {
        StubURLProtocol.reset()
        StubURLProtocol.responseBody = Data(#"{"text":"途中まで","truncated":true}"#.utf8)
        let formatter = KoegakiFormatter(baseURL: base, token: secretToken, session: StubURLProtocol.session())
        do {
            _ = try await formatter.format(FormatPrompt(system: "S", user: "U"))
            XCTFail("truncated はエラーになるはず")
        } catch {
            XCTAssertEqual(error as? VoiceCoreError, .formatTruncated)
        }
    }

    func testQuotaExceededCarriesResetDate() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.steps = [.status(429, Data(#"{"error":"quota_exceeded","resets_at":"2026-12-06T15:00:00Z"}"#.utf8))]
        do {
            _ = try await transcribe(transcriber())
            XCTFail("429はエラーになるはず")
        } catch {
            guard case .serviceError(let code, let resetsAt)? = error as? VoiceCoreError else {
                return XCTFail("想定外のエラー: \(error)")
            }
            XCTAssertEqual(code, "quota_exceeded")
            XCTAssertEqual(resetsAt, ISO8601DateFormatter().date(from: "2026-12-06T15:00:00Z"))
            let reset = try XCTUnwrap(KoegakiAccount.resetDateText(for: try XCTUnwrap(resetsAt)))
            XCTAssertEqual(
                error.localizedDescription,
                "今週の上限(2.5時間)に達しました。\(reset)に再び使えるようになります"
            )
        }
    }

    func testFormatQuotaExceededFallsBackToTranscript() async {
        StubURLProtocol.reset()
        StubURLProtocol.steps = [.status(429, Data(#"{"error":"format_quota_exceeded"}"#.utf8))]
        let formatter = KoegakiFormatter(baseURL: base, token: secretToken, session: StubURLProtocol.session())
        do {
            _ = try await formatter.format(FormatPrompt(system: "S", user: "U"))
            XCTFail("429はエラーになるはず")
        } catch {
            XCTAssertEqual(error as? VoiceCoreError, .serviceError(code: "format_quota_exceeded", resetsAt: nil))
            XCTAssertEqual(error.localizedDescription, "今週の清書の回数が上限に達したため、文字起こしをそのまま入力しました")
        }
    }

    func testSubscriptionInactiveAndUnauthorized() async {
        StubURLProtocol.reset()
        StubURLProtocol.steps = [
            .status(402, Data(#"{"error":"subscription_inactive"}"#.utf8)),
            .status(401, Data(#"{"error":"unauthorized"}"#.utf8)),
            .status(429, Data(#"{"error":"rate_limited"}"#.utf8)),
        ]
        let expected = [
            ("subscription_inactive", "無料体験または契約が終了しています。設定画面から契約を確認してください"),
            ("unauthorized", "Koegakiにログインしていません。設定画面から始めてください"),
            ("rate_limited", "短時間に送りすぎています。少し待ってからもう一度お試しください"),
        ]
        for (code, message) in expected {
            do {
                _ = try await transcribe(transcriber())
                XCTFail("エラーになるはず")
            } catch {
                XCTAssertEqual(error as? VoiceCoreError, .serviceError(code: code, resetsAt: nil))
                XCTAssertEqual(error.localizedDescription, message)
            }
        }
    }

    func testUnknownErrorFallsBackToHTTP() async {
        StubURLProtocol.reset()
        StubURLProtocol.steps = [.status(500, Data("oops".utf8))]
        do {
            _ = try await transcribe(transcriber())
            XCTFail("500はエラーになるはず")
        } catch {
            XCTAssertEqual(error as? VoiceCoreError, .http(status: 500, body: "oops"))
        }
    }

    func testTokenNeverAppearsInErrorMessages() async {
        let bodies: [(Int, String)] = [
            (401, #"{"error":"unauthorized"}"#),
            (402, #"{"error":"subscription_inactive"}"#),
            (429, #"{"error":"quota_exceeded","resets_at":"2026-12-06T15:00:00Z"}"#),
            (429, #"{"error":"rate_limited"}"#),
            (429, #"{"error":"format_quota_exceeded"}"#),
            (413, #"{"error":"audio_too_long"}"#),
            (413, #"{"error":"input_too_long"}"#),
            (400, #"{"error":"invalid_audio"}"#),
            (502, #"{"error":"upstream_error"}"#),
            (500, "internal"),
        ]
        for (status, body) in bodies {
            StubURLProtocol.reset()
            StubURLProtocol.steps = [.status(status, Data(body.utf8))]
            do {
                _ = try await transcribe(transcriber())
                XCTFail("エラーになるはず")
            } catch {
                XCTAssertFalse(error.localizedDescription.contains(secretToken))
                XCTAssertFalse("\(error)".contains(secretToken))
                XCTAssertFalse(error.localizedDescription.isEmpty)
            }
        }
        // 接続エラーの場合も
        StubURLProtocol.reset()
        StubURLProtocol.steps = [.fail(.cannotConnectToHost), .fail(.cannotConnectToHost)]
        do {
            _ = try await transcribe(transcriber())
            XCTFail("エラーになるはず")
        } catch {
            XCTAssertFalse(error.localizedDescription.contains(secretToken))
        }
    }

    func testWeeklyResetTextIsMondayMidnightInGivenTimeZone() throws {
        var jst = Calendar(identifier: .gregorian)
        jst.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-06T15:00:00Z"))
        XCTAssertEqual(KoegakiAccount.resetDateText(for: date, calendar: jst), "12月7日(月) 0:00")
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        XCTAssertEqual(KoegakiAccount.resetDateText(for: date, calendar: utc), "12月6日(日) 15:00")
    }

    func testAccountMeDecodesAndFormats() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.responseBody = Data(#"{"email":"a@example.com","status":"trialing","used_seconds":6480,"limit_seconds":9000,"resets_at":"2026-12-06T15:00:00.000Z"}"#.utf8)
        let client = KoegakiAccountClient(baseURL: base, token: secretToken, session: StubURLProtocol.session())
        let account = try await client.me()
        XCTAssertEqual(account.email, "a@example.com")
        XCTAssertEqual(account.status, .trialing)
        XCTAssertEqual(account.status.label, "無料体験中")
        XCTAssertNotNil(account.resetsAt)
        // 9000-6480 = 2520秒 = 42分
        XCTAssertEqual(account.remainingText, "残り 42分 / 2時間30分")
        let request = try XCTUnwrap(StubURLProtocol.lastRequest)
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.url?.path, "/v1/me")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer \(secretToken)")
    }

    func testAccountMeToleratesNullsAndUnknownStatus() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.responseBody = Data(#"{"email":null,"status":"weird","used_seconds":0,"limit_seconds":9000,"resets_at":null}"#.utf8)
        let client = KoegakiAccountClient(baseURL: base, token: secretToken, session: StubURLProtocol.session())
        let account = try await client.me()
        XCTAssertNil(account.email)
        XCTAssertEqual(account.status, .none)
        XCTAssertNil(account.resetsAt)
    }

    func testLinkSendsCodeWithoutAuthorization() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.responseBody = Data(#"{"token":"new-token"}"#.utf8)
        let client = KoegakiAccountClient(baseURL: base, session: StubURLProtocol.session())
        let token = try await client.link(code: "ABCD2345")
        XCTAssertEqual(token, "new-token")
        let request = try XCTUnwrap(StubURLProtocol.lastRequest)
        XCTAssertEqual(request.url?.path, "/v1/link")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(
            try XCTUnwrap(JSONSerialization.jsonObject(with: StubURLProtocol.lastRequestBody) as? [String: String]),
            ["code": "ABCD2345"]
        )
    }

    func testLinkCodeAndPortal() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.responseBody = Data(#"{"code":"ABCD2345","expires_at":"2026-12-02T10:00:00Z"}"#.utf8)
        let client = KoegakiAccountClient(baseURL: base, token: secretToken, session: StubURLProtocol.session())
        let link = try await client.linkCode()
        XCTAssertEqual(link.code, "ABCD2345")
        XCTAssertNotNil(link.expiresAt)

        StubURLProtocol.responseBody = Data(#"{"url":"https://billing.stripe.com/p/session/x"}"#.utf8)
        let url = try await client.portal()
        XCTAssertEqual(url.host, "billing.stripe.com")

        StubURLProtocol.responseBody = Data(#"{"url":"javascript:alert(1)"}"#.utf8)
        do {
            _ = try await client.portal()
            XCTFail("https以外は拒否するはず")
        } catch {
            XCTAssertEqual(error as? VoiceCoreError, .invalidResponse)
        }
    }

    func testLogoutPostsWithBearer() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.responseBody = Data("{}".utf8)
        let client = KoegakiAccountClient(baseURL: base, token: secretToken, session: StubURLProtocol.session())
        try await client.logout()
        let request = try XCTUnwrap(StubURLProtocol.lastRequest)
        XCTAssertEqual(request.url?.path, "/v1/logout")
        XCTAssertEqual(request.httpMethod, "POST")
    }

    func testDurationText() {
        XCTAssertEqual(KoegakiAccount.durationText(36000), "10時間")
        XCTAssertEqual(KoegakiAccount.durationText(9000), "2時間30分")
        XCTAssertEqual(KoegakiAccount.durationText(29520), "8時間12分")
        XCTAssertEqual(KoegakiAccount.durationText(2700), "45分")
        XCTAssertEqual(KoegakiAccount.durationText(-5), "0分")
    }
}
