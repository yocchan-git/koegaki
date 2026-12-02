import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum VoiceCoreError: Error, LocalizedError, Equatable, Sendable {
    case missingAPIKey(String)
    case http(status: Int, body: String)
    case invalidResponse
    /// 清書の出力が max_tokens で途中で切れた
    case formatTruncated
    /// Koegakiのサーバーが返したエラー(`{"error":"<code>"}`)。resetsAt は月の上限に達したときの再開日時
    case serviceError(code: String, resetsAt: Date?)

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey(let service):
            return "\(service)のAPIキーが未設定です。設定画面から入力してください"
        case .http(let status, let body):
            return "APIエラー(HTTP \(status)): \(body)"
        case .invalidResponse:
            return "APIから想定外の応答が返りました"
        case .formatTruncated:
            return "長すぎて清書が途中で切れたため、文字起こしをそのまま入力しました"
        case .serviceError(let code, let resetsAt):
            return Self.serviceMessage(code: code, resetsAt: resetsAt)
        }
    }
}

extension VoiceCoreError {
    private static func serviceMessage(code: String, resetsAt: Date?) -> String {
        switch code {
        case "quota_exceeded":
            var message = "今月の上限(10時間)に達しました。"
            if let resetsAt {
                let c = Calendar.current.dateComponents([.month, .day], from: resetsAt)
                if let month = c.month, let day = c.day {
                    message += "\(month)月\(day)日に再び使えるようになります"
                }
            }
            return message
        case "format_quota_exceeded":
            // 清書だけの失敗。文字起こしはそのまま入力される
            return "今月の清書の回数が上限に達したため、文字起こしをそのまま入力しました"
        case "subscription_inactive":
            return "無料体験または契約が終了しています。設定画面から契約を確認してください"
        case "unauthorized":
            return "Koegakiにログインしていません。設定画面から始めてください"
        case "rate_limited":
            return "短時間に送りすぎています。少し待ってからもう一度お試しください"
        case "audio_too_long":
            return "録音が長すぎます。短く区切ってもう一度お試しください"
        case "input_too_long":
            return "文章が長すぎて清書できません。短く区切ってもう一度お試しください"
        case "invalid_audio":
            return "音声を読み取れませんでした。もう一度録音してください"
        case "upstream_error":
            return "Koegakiのサーバーの先のサービスでエラーが起きました。少し待ってからもう一度お試しください"
        default:
            return "Koegakiのサーバーでエラーが起きました(\(code))"
        }
    }
}

enum HTTP {
    /// 再送する価値のある通信エラー(接続まわりの一時的な失敗)
    static func isRetryable(_ error: Error) -> Bool {
        guard let urlError = error as? URLError else { return false }
        switch urlError.code {
        case .timedOut, .networkConnectionLost, .notConnectedToInternet,
             .cannotConnectToHost, .secureConnectionFailed:
            return true
        default:
            return false
        }
    }

    /// - Parameter retrySession: 指定すると、接続まわりの失敗のとき1回だけ、このセッションで送り直す。
    ///   切れた接続を使い回さないよう、新しいセッションを返すこと。HTTPステータスエラーは送り直さない
    static func send(
        _ request: URLRequest,
        session: URLSession,
        retrySession: (@Sendable () -> URLSession)? = nil
    ) async throws -> Data {
        do {
            return try await perform(request, session: session)
        } catch {
            guard let retrySession, isRetryable(error) else { throw error }
            let fresh = retrySession()
            defer { fresh.finishTasksAndInvalidate() }
            return try await perform(request, session: fresh)
        }
    }

    private static func perform(_ request: URLRequest, session: URLSession) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw VoiceCoreError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let body = String(decoding: data.prefix(1000), as: UTF8.self)
            throw VoiceCoreError.http(status: http.statusCode, body: body)
        }
        return data
    }
}

/// 録音開始時にAPIホストへTLS接続を張っておく。結果は捨て、失敗は無視する(キーは送らない)
public enum Preconnect {
    public static func warm(_ urls: [URL], session: URLSession = .shared) {
        for url in urls {
            var request = URLRequest(url: url)
            request.httpMethod = "HEAD"
            request.timeoutInterval = 5
            let task = session.dataTask(with: request) { _, _, _ in }
            task.resume()
        }
    }

    public static let openAI = URL(string: "https://api.openai.com/v1/models")!
    public static let anthropic = URL(string: "https://api.anthropic.com/v1/models")!
}

struct MultipartForm {
    let boundary = "Boundary-\(UUID().uuidString)"
    private var body = Data()

    var contentType: String { "multipart/form-data; boundary=\(boundary)" }

    mutating func addField(_ name: String, _ value: String) {
        body.append("--\(boundary)\r\n")
        body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n")
        body.append("\(value)\r\n")
    }

    mutating func addFile(_ name: String, filename: String, mimeType: String, data: Data) {
        body.append("--\(boundary)\r\n")
        body.append("Content-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\n")
        body.append("Content-Type: \(mimeType)\r\n\r\n")
        body.append(data)
        body.append("\r\n")
    }

    func finalized() -> Data {
        var result = body
        result.append("--\(boundary)--\r\n")
        return result
    }
}

private extension Data {
    mutating func append(_ string: String) {
        append(Data(string.utf8))
    }
}
