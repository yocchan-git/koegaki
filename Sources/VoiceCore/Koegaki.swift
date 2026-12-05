import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Koegakiのサーバー(課金用)のクライアント。
// 端末トークンはAuthorizationヘッダーにだけ入れ、エラーメッセージ・ログには出さない。

enum KoegakiHTTP {
    static func parseDate(_ string: String) -> Date? {
        let plain = ISO8601DateFormatter()
        if let date = plain.date(from: string) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: string)
    }

    static let unauthorized = VoiceCoreError.serviceError(code: "unauthorized", resetsAt: nil)

    /// サーバーのエラー応答(`{"error":"<code>"}`)を `.serviceError` に変換する。知らない形式はそのまま返す
    static func mapError(_ error: Error) -> Error {
        guard case .http(_, let body)? = error as? VoiceCoreError else { return error }
        struct Body: Decodable {
            let error: String
            let resets_at: String?
        }
        guard let decoded = try? JSONDecoder().decode(Body.self, from: Data(body.utf8)) else { return error }
        let known: Set<String> = [
            "unauthorized", "subscription_inactive", "quota_exceeded", "rate_limited",
            "audio_too_long", "input_too_long", "invalid_audio", "upstream_error", "format_quota_exceeded",
        ]
        guard known.contains(decoded.error) else { return error }
        return VoiceCoreError.serviceError(code: decoded.error, resetsAt: decoded.resets_at.flatMap(parseDate))
    }

    static func request(
        base: URL,
        path: String,
        method: String = "POST",
        token: String?,
        timeout: TimeInterval = 15
    ) -> URLRequest {
        var request = URLRequest(url: base.appendingPathComponent(path))
        request.httpMethod = method
        request.timeoutInterval = timeout
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        return request
    }

    static func send(
        _ request: URLRequest,
        session: URLSession,
        retrySession: (@Sendable () -> URLSession)? = nil
    ) async throws -> Data {
        do {
            return try await HTTP.send(request, session: session, retrySession: retrySession)
        } catch {
            throw mapError(error)
        }
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        guard let decoded = try? JSONDecoder().decode(type, from: data) else { throw VoiceCoreError.invalidResponse }
        return decoded
    }
}

/// Koegakiのサーバー経由の文字起こし(POST /v1/transcribe)
public struct KoegakiTranscriber: Transcriber {
    public var baseURL: URL
    public var token: String
    public var session: URLSession
    /// 再送時だけ使う新しいセッションの作り方(テストで差し替える)
    public var retrySessionFactory: @Sendable () -> URLSession

    public init(
        baseURL: URL,
        token: String,
        session: URLSession = .shared,
        retrySessionFactory: @escaping @Sendable () -> URLSession = { URLSession(configuration: .ephemeral) }
    ) {
        self.baseURL = baseURL
        self.token = token
        self.session = session
        self.retrySessionFactory = retrySessionFactory
    }

    public func transcribe(audio: Data, filename: String, mimeType: String, hints: [String]) async throws -> String {
        guard !token.isEmpty else { throw KoegakiHTTP.unauthorized }

        // モデル・言語はサーバーが決める。送るのは音声と用語のヒントだけ
        var form = MultipartForm()
        if let prompt = OpenAITranscriber.hintPrompt(hints) {
            form.addField("prompt", prompt)
        }
        form.addFile("file", filename: filename, mimeType: mimeType, data: audio)

        var request = KoegakiHTTP.request(
            base: baseURL,
            path: "v1/transcribe",
            token: token,
            timeout: OpenAITranscriber.timeout(forAudioBytes: audio.count)
        )
        request.setValue(form.contentType, forHTTPHeaderField: "Content-Type")
        request.httpBody = form.finalized()

        let data = try await KoegakiHTTP.send(request, session: session, retrySession: retrySessionFactory)
        struct Response: Decodable { let text: String }
        let decoded = try KoegakiHTTP.decode(Response.self, from: data)
        return decoded.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Koegakiのサーバー経由の清書(POST /v1/format)
public struct KoegakiFormatter: TextFormatter {
    public var baseURL: URL
    public var token: String
    public var session: URLSession

    public init(baseURL: URL, token: String, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.token = token
        self.session = session
    }

    public func format(_ prompt: FormatPrompt) async throws -> String {
        guard !token.isEmpty else { throw KoegakiHTTP.unauthorized }

        struct Body: Encodable { let system: String; let user: String }
        var request = KoegakiHTTP.request(base: baseURL, path: "v1/format", token: token, timeout: 30)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Body(system: prompt.system, user: prompt.user))

        let data = try await KoegakiHTTP.send(request, session: session)
        struct Response: Decodable { let text: String; let truncated: Bool? }
        let decoded = try KoegakiHTTP.decode(Response.self, from: data)
        if decoded.truncated == true { throw VoiceCoreError.formatTruncated }
        return OutputSanitizer.clean(decoded.text)
    }
}

/// 契約の状態
public enum KoegakiStatus: String, Codable, Equatable, Sendable {
    case trialing, active, pastDue = "past_due", canceled, none

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = KoegakiStatus(rawValue: raw) ?? .none
    }

    public var label: String {
        switch self {
        case .trialing: return "無料体験中"
        case .active: return "契約中"
        case .pastDue: return "支払いに問題あり"
        case .canceled: return "終了"
        case .none: return "未契約"
        }
    }
}

/// GET /v1/me の結果
public struct KoegakiAccount: Decodable, Equatable, Sendable {
    public var email: String?
    public var status: KoegakiStatus
    public var usedSeconds: Int
    public var limitSeconds: Int
    public var resetsAt: Date?

    public init(email: String?, status: KoegakiStatus, usedSeconds: Int, limitSeconds: Int, resetsAt: Date?) {
        self.email = email
        self.status = status
        self.usedSeconds = usedSeconds
        self.limitSeconds = limitSeconds
        self.resetsAt = resetsAt
    }

    enum CodingKeys: String, CodingKey {
        case email, status, usedSeconds = "used_seconds", limitSeconds = "limit_seconds", resetsAt = "resets_at"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        email = try c.decodeIfPresent(String.self, forKey: .email)
        status = try c.decode(KoegakiStatus.self, forKey: .status)
        usedSeconds = try c.decode(Int.self, forKey: .usedSeconds)
        limitSeconds = try c.decode(Int.self, forKey: .limitSeconds)
        resetsAt = try c.decodeIfPresent(String.self, forKey: .resetsAt).flatMap(KoegakiHTTP.parseDate)
    }

    public var remainingSeconds: Int { max(0, limitSeconds - usedSeconds) }

    /// 例: 「残り 2時間10分 / 2時間30分」
    public var remainingText: String {
        "残り \(Self.durationText(remainingSeconds)) / \(Self.durationText(limitSeconds))"
    }

    /// 例: 「2時間10分」「2時間30分」「45分」
    public static func durationText(_ seconds: Int) -> String {
        let minutes = max(0, seconds) / 60
        let h = minutes / 60, m = minutes % 60
        if h > 0 && m > 0 { return "\(h)時間\(m)分" }
        if h > 0 { return "\(h)時間" }
        return "\(m)分"
    }

    /// 例: 「12月7日(月) 0:00」。毎週月曜0時(日本時間)のリセットを、指定したカレンダーのタイムゾーンで表す
    public var resetDateText: String? {
        guard let resetsAt else { return nil }
        return Self.resetDateText(for: resetsAt)
    }

    public static func resetDateText(for date: Date, calendar: Calendar = .current) -> String? {
        let c = calendar.dateComponents([.month, .day, .weekday, .hour, .minute], from: date)
        guard let month = c.month, let day = c.day, let weekday = c.weekday,
              let hour = c.hour, let minute = c.minute else { return nil }
        let names = ["日", "月", "火", "水", "木", "金", "土"]
        let minuteText = minute < 10 ? "0\(minute)" : "\(minute)"
        return "\(month)月\(day)日(\(names[(weekday - 1) % 7])) \(hour):\(minuteText)"
    }
}

/// 別のMacで使うためのコード
public struct KoegakiLinkCode: Equatable, Sendable {
    public var code: String
    public var expiresAt: Date?
}

/// アカウント操作(me / link-code / link / logout / portal)
public struct KoegakiAccountClient: Sendable {
    public var baseURL: URL
    public var token: String
    public var session: URLSession

    public init(baseURL: URL, token: String = "", session: URLSession = .shared) {
        self.baseURL = baseURL
        self.token = token
        self.session = session
    }

    private func authorized(_ path: String, method: String = "POST") throws -> URLRequest {
        guard !token.isEmpty else { throw KoegakiHTTP.unauthorized }
        return KoegakiHTTP.request(base: baseURL, path: path, method: method, token: token)
    }

    public func me() async throws -> KoegakiAccount {
        let data = try await KoegakiHTTP.send(try authorized("v1/me", method: "GET"), session: session)
        return try KoegakiHTTP.decode(KoegakiAccount.self, from: data)
    }

    public func linkCode() async throws -> KoegakiLinkCode {
        let data = try await KoegakiHTTP.send(try authorized("v1/link-code"), session: session)
        struct Response: Decodable { let code: String; let expires_at: String? }
        let decoded = try KoegakiHTTP.decode(Response.self, from: data)
        return KoegakiLinkCode(code: decoded.code, expiresAt: decoded.expires_at.flatMap(KoegakiHTTP.parseDate))
    }

    /// コードを端末トークンに換える(認証なし)
    public func link(code: String) async throws -> String {
        var request = KoegakiHTTP.request(base: baseURL, path: "v1/link", token: nil)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        struct Body: Encodable { let code: String }
        request.httpBody = try JSONEncoder().encode(Body(code: code))
        let data = try await KoegakiHTTP.send(request, session: session)
        struct Response: Decodable { let token: String }
        return try KoegakiHTTP.decode(Response.self, from: data).token
    }

    public func logout() async throws {
        _ = try await KoegakiHTTP.send(try authorized("v1/logout"), session: session)
    }

    /// 契約の管理(解約・カード変更)ページのURL
    public func portal() async throws -> URL {
        let data = try await KoegakiHTTP.send(try authorized("v1/portal"), session: session)
        struct Response: Decodable { let url: String }
        guard let url = URL(string: try KoegakiHTTP.decode(Response.self, from: data).url),
              url.scheme == "https"
        else { throw VoiceCoreError.invalidResponse }
        return url
    }
}
