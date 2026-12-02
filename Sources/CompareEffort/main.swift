// compare-effort: 清書の `effort` を既定と "low" で比べる開発用ツール(アプリには含まれない)。
//
// 注意: Anthropic の API の料金がかかる(履歴の最大20件 × 2通り = 最大40回の呼び出し)。
//
// 使い方:
//   ANTHROPIC_API_KEY=sk-ant-... swift run compare-effort > compare.md
//   swift run compare-effort --limit 5     # 件数を減らす(既定は20)
//   swift run compare-effort --model claude-haiku-5-5
//
// 履歴(~/Library/Application Support/Koegaki/history.jsonl)の文字起こしを最新から読み、
// アプリと同じ FormatPromptBuilder のプロンプトで、既定と output_config {"effort":"low"} の2通りで清書する。
// 結果と所要時間を並べた Markdown を標準出力に出す(進行状況は標準エラー)。
// APIキーは環境変数 ANTHROPIC_API_KEY からだけ読み、出力しない。temperature は送らない。
// 履歴・config.json は読むだけで、書き換えない。
import Foundation
import VoiceCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("エラー: \(message)\n".utf8))
    exit(1)
}

func log(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

// 引数
var limit = 20
var modelOption = "claude-haiku-5-5"
var args = Array(CommandLine.arguments.dropFirst())
while let arg = args.first {
    args.removeFirst()
    switch arg {
    case "--limit":
        guard let value = args.first.flatMap({ Int($0) }), value > 0 else { fail("--limit には正の整数を指定してください") }
        limit = min(value, 20)
        args.removeFirst()
    case "--model":
        guard let value = args.first, !value.isEmpty else { fail("--model にはモデル名を指定してください") }
        modelOption = value
        args.removeFirst()
    default:
        fail("知らない引数です: \(arg)")
    }
}

let model = modelOption
guard let apiKey = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"], !apiKey.isEmpty else {
    fail("環境変数 ANTHROPIC_API_KEY が未設定です")
}

// 履歴と設定(読むだけ)
let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("Koegaki", isDirectory: true)
let history = HistoryLog(fileURL: support.appendingPathComponent("history.jsonl"))
let entries = history.recent(limit: limit).reversed().filter { !$0.rawTranscript.isEmpty }  // 最新から
guard !entries.isEmpty else { fail("履歴が見つかりません: \(history.fileURL.path)") }

let config: VoiceConfig = {
    guard let data = try? Data(contentsOf: support.appendingPathComponent("config.json")),
          let decoded = try? VoiceConfig.decode(from: data)
    else { return .default }
    return decoded
}()

struct Outcome {
    var text: String
    var seconds: Double
}

func format(_ prompt: FormatPrompt, effort: String?) async -> Outcome {
    struct Message: Encodable { let role: String; let content: String }
    struct OutputConfig: Encodable { let effort: String }
    // temperature は送らない
    struct Body: Encodable {
        let model: String
        let max_tokens: Int
        let system: String
        let messages: [Message]
        let output_config: OutputConfig?
    }
    var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
    request.httpMethod = "POST"
    request.timeoutInterval = 60
    request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
    request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    let body = Body(
        model: model,
        max_tokens: 8192,
        system: prompt.system,
        messages: [Message(role: "user", content: prompt.user)],
        output_config: effort.map { OutputConfig(effort: $0) }
    )
    request.httpBody = try? JSONEncoder().encode(body)

    let start = Date()
    do {
        let (data, response) = try await URLSession.shared.data(for: request)
        let seconds = Date().timeIntervalSince(start)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            return Outcome(text: "(エラー HTTP \(status): \(String(decoding: data.prefix(300), as: UTF8.self)))", seconds: seconds)
        }
        struct Response: Decodable {
            struct Block: Decodable { let type: String; let text: String? }
            let content: [Block]
        }
        guard let decoded = try? JSONDecoder().decode(Response.self, from: data) else {
            return Outcome(text: "(応答を読めませんでした)", seconds: seconds)
        }
        let text = decoded.content.compactMap { $0.type == "text" ? $0.text : nil }.joined()
        return Outcome(text: OutputSanitizer.clean(text), seconds: seconds)
    } catch {
        return Outcome(text: "(通信エラー: \(error.localizedDescription))", seconds: Date().timeIntervalSince(start))
    }
}

func cell(_ text: String) -> String {
    text.replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: "<br>")
}

var rows: [String] = []
var totals = (normal: 0.0, low: 0.0)
for (index, entry) in entries.enumerated() {
    log("\(index + 1)/\(entries.count) ...")
    let profile = config.profiles.first { $0.id == entry.profileID }
        ?? config.profiles.first { $0.id == config.defaultProfileID }
        ?? config.profiles[0]
    // 履歴にはアプリ名しかない(ウィンドウタイトルはLLMに送らないので、アプリと同じ条件になる)
    let prompt = FormatPromptBuilder.build(
        transcript: entry.rawTranscript,
        profile: profile,
        dictionary: config.dictionary,
        context: AppContext(appName: entry.appName)
    )
    let normal = await format(prompt, effort: nil)
    let low = await format(prompt, effort: "low")
    totals.normal += normal.seconds
    totals.low += low.seconds
    rows.append(
        "| \(index + 1) | \(cell(entry.appName)) / \(cell(profile.name)) | \(cell(entry.rawTranscript)) | "
        + "\(cell(normal.text)) | \(String(format: "%.2f", normal.seconds)) | "
        + "\(cell(low.text)) | \(String(format: "%.2f", low.seconds)) |"
    )
}

let count = Double(entries.count)
print("# 清書の effort の比較")
print()
print("- モデル: \(model)")
print("- 件数: \(entries.count)(履歴の新しい順)")
print("- 平均の所要時間: 既定 \(String(format: "%.2f", totals.normal / count)) 秒 / low \(String(format: "%.2f", totals.low / count)) 秒")
print()
print("| # | アプリ / 文体 | 文字起こし | 既定 | 秒 | effort=low | 秒 |")
print("|---|---|---|---|---|---|---|")
rows.forEach { print($0) }
