import AppKit
import AVFoundation
import VoiceCore

@MainActor
final class AppState: ObservableObject {
    enum Phase: Equatable {
        case idle
        case recording
        case processing
        case error(String)

        var symbolName: String {
            switch self {
            case .idle: return "mic"
            case .recording: return "mic.fill"
            case .processing: return "ellipsis.circle"
            case .error: return "exclamationmark.triangle"
            }
        }

        func label(recordingKey: Prefs.RecordingKey) -> String {
            switch self {
            case .idle: return "待機中(\(recordingKey.label)長押しで録音)"
            case .recording: return "録音中…"
            case .processing: return "文字起こし・整形中…"
            case .error(let message): return "エラー: \(message)"
            }
        }
    }

    /// 短押し(トグル)と長押し(押している間だけ録音)を分ける閾値
    private static let holdThreshold: TimeInterval = 0.4
    /// これより短い録音は誤操作とみなして捨てる
    private static let minimumAudioSeconds: TimeInterval = 0.3

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var lastResult: DictationResult?
    @Published private(set) var config: VoiceConfig
    @Published private(set) var configError: String?
    @Published private(set) var accessibilityTrusted = Paster.isTrusted
    /// 長押しで録音するキー
    @Published private(set) var recordingKey = Prefs.recordingKey
    /// 録音の上限が近いときの案内(例: 「残り30秒」)
    @Published private(set) var recordingWarning: String?
    /// 直前に失敗した録音(最新の1件だけ)。文字起こしまで成功したら消す
    @Published private(set) var failedRecording: FailedRecording?
    /// Koegakiのアカウント情報(未取得・未ログインなら nil)
    @Published private(set) var account: KoegakiAccount?
    /// 端末トークンを持っているか(Koegakiにログイン済みか)
    @Published private(set) var loggedIn = !(KeychainStore.get(.deviceToken) ?? "").isEmpty
    /// 起動時・ログイン時のアカウント情報の取得に失敗したときのメッセージ
    @Published private(set) var accountError: String?
    /// メニューに短く出す知らせ(例: ログインしました)
    @Published private(set) var notice: String?
    private var noticeTask: Task<Void, Never>?

    struct FailedRecording {
        let url: URL
        let duration: TimeInterval
        let context: AppContext
    }

    private let recorder = AudioRecorder()
    private let hotkey = HotkeyManager()
    private let holdMonitor = RightModifierHoldMonitor()
    private let history = HistoryLog(fileURL: ConfigStore.historyURL)
    private var targetContext = AppContext()
    private var pressStartedAt: Date?
    /// 録音キーの長押しで録音を始めたか(⌃⌥Spaceでの録音と区別する)
    private var recordingByHoldKey = false
    /// 上限の予告と自動停止のタイマー(メインアクターのTask)
    private var limitWarningTask: Task<Void, Never>?
    private var limitStopTask: Task<Void, Never>?

    /// koegaki://activate?token=... を受け取る(決済完了後にサーバーが開く)。それ以外のURLは無視する
    func handleURL(_ url: URL) {
        guard url.scheme?.lowercased() == "koegaki", url.host?.lowercased() == "activate" else { return }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let token = items.first(where: { $0.name == "token" })?.value?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let state = items.first(where: { $0.name == "state" })?.value

        // 自分が「7日間無料で始める」で作った state と一致するときだけログインする(使い捨て)
        var pending = Prefs.pendingActivation
        let valid = ActivationChallenge.consume(state, pending: &pending)
        Prefs.pendingActivation = pending
        guard valid, !token.isEmpty else {
            showNotice("ログインのリンクが無効でした。設定画面からもう一度お試しください")
            return
        }
        completeLogin(token: token)
    }

    /// トークンを保存して Koegaki の使い方に切り替え、アカウント情報を取り直す
    private func completeLogin(token: String) {
        guard KeychainStore.set(token, for: .deviceToken) else {
            accountError = "トークンをキーチェーンに保存できませんでした"
            return
        }
        Prefs.backend = .koegaki
        loggedIn = true
        account = nil
        showNotice("Koegakiにログインしました")
        Task { await refreshAccount() }
    }

    private func showNotice(_ text: String) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    // MARK: - Koegakiのアカウント

    private func accountClient() -> KoegakiAccountClient {
        KoegakiAccountClient(baseURL: Prefs.serverURL, token: KeychainStore.get(.deviceToken) ?? "")
    }

    /// アカウント情報を取り直す。silent のときは失敗を無視する(文字起こし成功のたびの更新用)
    func refreshAccount(silent: Bool = false) async {
        guard loggedIn else { return }
        do {
            account = try await accountClient().me()
            accountError = nil
        } catch {
            if !silent { accountError = error.localizedDescription }
        }
    }

    /// 「7日間無料で始める」。決済ページをブラウザで開く
    func startCheckout() {
        let challenge = ActivationChallenge.make()
        Prefs.pendingActivation = challenge
        var components = URLComponents(url: Prefs.serverURL.appendingPathComponent("checkout"), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "state", value: challenge.state)]
        if let url = components?.url { NSWorkspace.shared.open(url) }
    }

    /// 別のMacで表示されたコードでつなぐ
    func link(code: String) async throws {
        let normalized = code.filter { !$0.isWhitespace }.uppercased()
        let token = try await KoegakiAccountClient(baseURL: Prefs.serverURL).link(code: normalized)
        completeLogin(token: token)
    }

    /// 別のMacで使うためのコードを作る
    func makeLinkCode() async throws -> KoegakiLinkCode {
        try await accountClient().linkCode()
    }

    /// 契約の管理ページをブラウザで開く
    func openPortal() async throws {
        let url = try await accountClient().portal()
        NSWorkspace.shared.open(url)
    }

    /// サーバーに知らせてからトークンを消す。サーバーの呼び出しが失敗しても消す
    func logout() async {
        let client = accountClient()
        try? await client.logout()
        KeychainStore.set("", for: .deviceToken)
        loggedIn = false
        account = nil
        accountError = nil
    }

    init() {
        let loaded = ConfigStore.loadOrCreate()
        config = loaded.config
        configError = loaded.error

        hotkey.onPress = { [weak self] in self?.hotkeyPressed() }
        hotkey.onRelease = { [weak self] in self?.hotkeyReleased() }
        hotkey.register()

        holdMonitor.key = recordingKey
        holdMonitor.onPress = { [weak self] in self?.holdKeyPressed() ?? false }
        holdMonitor.onRelease = { [weak self] in self?.holdKeyReleased() }
        holdMonitor.onCancel = { [weak self] in self?.cancelRecording() }
        holdMonitor.start()

        if !Paster.isTrusted {
            Paster.promptForAccessibility()
        }

        if Prefs.backend == .koegaki, loggedIn {
            Task { await refreshAccount() }
        }
    }

    // MARK: - ホットキー

    private func hotkeyPressed() {
        refreshPermissions()
        switch phase {
        case .idle, .error:
            pressStartedAt = Date()
            startRecording()
        case .recording:
            // トグルモードで録音中 → 2回目の押下で停止
            pressStartedAt = nil
            recordingByHoldKey = false
            stopAndProcess()
        case .processing:
            NSSound.beep()
        }
    }

    private func hotkeyReleased() {
        guard phase == .recording, let startedAt = pressStartedAt else { return }
        pressStartedAt = nil
        if Date().timeIntervalSince(startedAt) >= Self.holdThreshold {
            // 長押しモード → 離したら停止
            stopAndProcess()
        }
        // 短押しなら録音を続け、次の押下で停止する
    }

    // MARK: - 録音キー(右⌘/右⌥)の長押し

    /// 録音キーが押された。録音を始めたら true(録音中・処理中は無視して false)
    private func holdKeyPressed() -> Bool {
        refreshPermissions()
        switch phase {
        case .idle, .error:
            pressStartedAt = nil
            startRecording()
            recordingByHoldKey = (phase == .recording)
            return recordingByHoldKey
        case .recording, .processing:
            return false
        }
    }

    private func holdKeyReleased() {
        guard recordingByHoldKey, phase == .recording else { return }
        stopAndProcess()
    }

    /// 録音を取り消す。音声は破棄し、何も送らず、停止音も鳴らさない
    func cancelRecording() {
        guard recordingByHoldKey, phase == .recording else { return }
        recordingByHoldKey = false
        cancelLimitTimers()
        if let recording = recorder.stop() {
            try? FileManager.default.removeItem(at: recording.url)
        }
        phase = .idle
    }

    // MARK: - 録音

    private func startRecording() {
        switch AudioRecorder.permission {
        case .authorized:
            break
        case .notDetermined:
            Task {
                let granted = await AudioRecorder.requestPermission()
                phase = granted ? .idle : .error("マイクへのアクセスが許可されていません")
            }
            return
        default:
            phase = .error("マイクへのアクセスが許可されていません(システム設定 > プライバシーとセキュリティ > マイク)")
            return
        }

        // 録音開始時点の前面アプリを入力先として覚えておく
        targetContext = ContextDetector.current()
        do {
            try recorder.start()
            phase = .recording
            Sounds.start()
            startLimitTimers()
            warmConnections()
        } catch {
            phase = .error("録音を開始できませんでした: \(error.localizedDescription)")
        }
    }

    private func stopAndProcess() {
        recordingByHoldKey = false
        cancelLimitTimers()
        guard let recording = recorder.stop() else {
            phase = .idle
            return
        }

        // 短すぎる録音(右⌘のちょっとした接触など)は音も鳴らさず黙って捨てる
        guard recording.duration >= Self.minimumAudioSeconds else {
            try? FileManager.default.removeItem(at: recording.url)
            phase = .idle
            return
        }
        Sounds.stop()

        process(FailedRecording(url: recording.url, duration: recording.duration, context: targetContext))
    }

    /// 録音ファイルを 文字起こし → 清書 → 貼り付け する。成功したときだけ録音を消し、失敗したら「直前の失敗した録音」として残す
    private func process(_ recording: FailedRecording) {
        let pipeline: DictationPipeline
        do {
            pipeline = try makePipeline()
        } catch {
            keepAsFailed(recording)
            phase = .error(error.localizedDescription)
            return
        }

        phase = .processing
        let restoreClipboard = Prefs.restoreClipboard

        Task {
            do {
                let audio = try Data(contentsOf: recording.url)
                let result = try await pipeline.run(
                    audio: audio,
                    filename: "speech.m4a",
                    mimeType: "audio/mp4",
                    audioSeconds: recording.duration,
                    context: recording.context
                )
                // 文字起こしまで成功した
                discardFailedRecording(ifURL: recording.url)
                try? FileManager.default.removeItem(at: recording.url)
                lastResult = result
                try? history.append(result)
                if Prefs.backend == .koegaki {
                    // 残り時間を更新する。失敗しても気にしない
                    Task { await refreshAccount(silent: true) }
                }

                var outcome = Paster.PasteOutcome.pasted
                if !result.finalText.isEmpty {
                    outcome = await Paster.paste(result.finalText, restoreClipboard: restoreClipboard)
                }

                var messages: [String] = []
                if let formatError = result.formatError {
                    if formatError == VoiceCoreError.formatTruncated.errorDescription {
                        messages.append(formatError)
                    } else {
                        messages.append("整形に失敗したため文字起こしをそのまま入力しました(\(formatError))")
                    }
                }
                if outcome == .leftOnClipboard {
                    refreshPermissions()
                    messages.append("アクセシビリティが未許可のため、結果をクリップボードに残しました(⌘Vで貼り付けてください)")
                }
                phase = messages.isEmpty ? .idle : .error(messages.joined(separator: " / "))
            } catch {
                keepAsFailed(recording)
                phase = .error(error.localizedDescription)
            }
        }
    }

    /// 失敗した録音を最新の1件だけ残す(古いものは消す)
    private func keepAsFailed(_ recording: FailedRecording) {
        if let old = failedRecording, old.url != recording.url {
            try? FileManager.default.removeItem(at: old.url)
        }
        failedRecording = recording
    }

    private func discardFailedRecording(ifURL url: URL) {
        if failedRecording?.url == url { failedRecording = nil }
    }

    /// メニューの「直前の録音を送り直す」。録音開始時の入力先(前面アプリ・文体)のまま処理をやり直す
    func retryFailedRecording() {
        guard let failed = failedRecording else { return }
        switch phase {
        case .idle, .error:
            process(failed)
        case .recording, .processing:
            NSSound.beep()
        }
    }

    // MARK: - 録音時間の上限

    private func startLimitTimers() {
        cancelLimitTimers()
        let max = AudioRecorder.maxDuration
        let warnAt = max - AudioRecorder.warningLeadTime
        limitWarningTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(warnAt * 1_000_000_000))
            guard !Task.isCancelled, let self, self.phase == .recording else { return }
            self.recordingWarning = "残り\(Int(AudioRecorder.warningLeadTime))秒"
            NSSound.beep()
        }
        limitStopTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max * 1_000_000_000))
            guard !Task.isCancelled, let self, self.phase == .recording else { return }
            // 右⌘を離したときと同じ流れ
            self.stopAndProcess()
        }
    }

    private func cancelLimitTimers() {
        limitWarningTask?.cancel()
        limitStopTask?.cancel()
        limitWarningTask = nil
        limitStopTask = nil
        recordingWarning = nil
    }

    // MARK: - 事前接続

    /// 録音中にTLS接続を温めておく(結果は捨てる)
    private func warmConnections() {
        switch Prefs.backend {
        case .koegaki:
            Preconnect.warm([Prefs.serverURL.appendingPathComponent("health")])
        case .ownKeys:
            var urls = [Preconnect.openAI]
            if Prefs.formattingEnabled { urls.append(Preconnect.anthropic) }
            Preconnect.warm(urls)
        }
    }

    private func makePipeline() throws -> DictationPipeline {
        let transcriber: any Transcriber
        var formatter: (any TextFormatter)?

        switch Prefs.backend {
        case .koegaki:
            // トークンがなければ録音を残して「ログインしていません」を出す
            guard let token = KeychainStore.get(.deviceToken), !token.isEmpty else {
                throw VoiceCoreError.serviceError(code: "unauthorized", resetsAt: nil)
            }
            let server = Prefs.serverURL
            transcriber = KoegakiTranscriber(baseURL: server, token: token)
            if Prefs.formattingEnabled {
                formatter = KoegakiFormatter(baseURL: server, token: token)
            }
        case .ownKeys:
            let openAIKey = KeychainStore.get(.openAI) ?? ""
            guard !openAIKey.isEmpty else { throw VoiceCoreError.missingAPIKey("OpenAI") }
            transcriber = OpenAITranscriber(apiKey: openAIKey, model: Prefs.transcribeModel)
            if Prefs.formattingEnabled {
                let anthropicKey = KeychainStore.get(.anthropic) ?? ""
                guard !anthropicKey.isEmpty else { throw VoiceCoreError.missingAPIKey("Anthropic") }
                formatter = AnthropicFormatter(apiKey: anthropicKey, model: Prefs.formatModel)
            }
        }
        return DictationPipeline(transcriber: transcriber, formatter: formatter, config: config)
    }

    // MARK: - メニューからの操作

    func reloadConfig() {
        let loaded = ConfigStore.loadOrCreate()
        config = loaded.config
        configError = loaded.error
    }

    func refreshPermissions() {
        let trusted = Paster.isTrusted
        // 許可された直後は、起動時に作ったグローバル監視が届かないことがあるので作り直す
        let justGranted = trusted && !accessibilityTrusted
        accessibilityTrusted = trusted
        if justGranted { holdMonitor.start() }
    }

    /// 録音キーを切り替える(再起動不要)。録音中なら取り消す
    func setRecordingKey(_ key: Prefs.RecordingKey) {
        guard key != recordingKey else { return }
        cancelRecording()
        Prefs.recordingKey = key
        recordingKey = key
        holdMonitor.key = key
    }

    /// APIキーをキーチェーンに保存する(設定画面とオンボーディングで共通)
    func saveAPIKeys(openAI: String, anthropic: String) -> Bool {
        KeychainStore.set(openAI, for: .openAI) && KeychainStore.set(anthropic, for: .anthropic)
    }

    func copyToClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func clearError() {
        if case .error = phase { phase = .idle }
    }
}

enum Sounds {
    static func start() { NSSound(named: "Tink")?.play() }
    static func stop() { NSSound(named: "Pop")?.play() }
}
