import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum VoiceCoreError: Error, LocalizedError, Equatable, Sendable {
    case missingAPIKey(String)
    case http(status: Int, body: String)
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey(let service):
            return "\(service)のAPIキーが未設定です。設定画面から入力してください"
        case .http(let status, let body):
            return "APIエラー(HTTP \(status)): \(body)"
        case .invalidResponse:
            return "APIから想定外の応答が返りました"
        }
    }
}

enum HTTP {
    static func send(_ request: URLRequest, session: URLSession) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw VoiceCoreError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let body = String(decoding: data.prefix(1000), as: UTF8.self)
            throw VoiceCoreError.http(status: http.statusCode, body: body)
        }
        return data
    }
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
