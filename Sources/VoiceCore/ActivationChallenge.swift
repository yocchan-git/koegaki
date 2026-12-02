import Foundation

/// 決済からのログイン(koegaki://activate)を、開始した本人のものだけに限るための使い捨ての state。
/// 「7日間無料で始める」を押したときに作り、リンクで返ってきた state と照合する。
public struct ActivationChallenge: Codable, Equatable, Sendable {
    public var state: String
    public var createdAt: Date

    /// 有効期間(24時間)。決済中にアプリを再起動しても照合できるよう、保存して使う
    public static let lifetime: TimeInterval = 24 * 60 * 60

    public init(state: String, createdAt: Date) {
        self.state = state
        self.createdAt = createdAt
    }

    /// 32バイトの暗号学的な乱数を base64url で表した state を作る
    public static func make(now: Date = Date()) -> ActivationChallenge {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<32).map { _ in UInt8.random(in: 0...255, using: &generator) }
        let encoded = Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return ActivationChallenge(state: encoded, createdAt: now)
    }

    public func isExpired(now: Date) -> Bool {
        now.timeIntervalSince(createdAt) > Self.lifetime || createdAt.timeIntervalSince(now) > 60
    }

    /// 返ってきた state を照合する。一致して期限内なら true にして、保存中の state を消す(使い捨て)。
    /// 期限切れなら消して false。不一致・state なしは何も変えずに false
    public static func consume(_ candidate: String?, pending: inout ActivationChallenge?, now: Date = Date()) -> Bool {
        guard let current = pending else { return false }
        if current.isExpired(now: now) {
            pending = nil
            return false
        }
        guard let candidate, constantTimeEqual(candidate, current.state) else { return false }
        pending = nil
        return true
    }

    private static func constantTimeEqual(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<x.count { diff |= x[i] ^ y[i] }
        return diff == 0
    }
}
