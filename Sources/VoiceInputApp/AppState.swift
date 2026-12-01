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

        var label: String {
            switch self {
            case .idle: return "待機中(⌃⌥Spaceで録音)"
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

    private let recorder = AudioRecorder()
    private let hotkey = HotkeyManager()
    private let history = HistoryLog(fileURL: ConfigStore.historyURL)
    private var targetContext = AppContext()
    private var pressStartedAt: Date?

    init() {
        let loaded = ConfigStore.loadOrCreate()
        config = loaded.config
        configError = loaded.error

        hotkey.onPress = { [weak self] in self?.hotkeyPressed() }
        hotkey.onRelease = { [weak self] in self?.hotkeyReleased() }
        hotkey.register()

        if !Paster.isTrusted {
            Paster.promptForAccessibility()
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
        } catch {
            phase = .error("録音を開始できませんでした: \(error.localizedDescription)")
        }
    }

    private func stopAndProcess() {
        guard let recording = recorder.stop() else {
            phase = .idle
            return
        }
        Sounds.stop()

        guard recording.duration >= Self.minimumAudioSeconds else {
            try? FileManager.default.removeItem(at: recording.url)
            phase = .idle
            return
        }

        let pipeline: DictationPipeline
        do {
            pipeline = try makePipeline()
        } catch {
            try? FileManager.default.removeItem(at: recording.url)
            phase = .error(error.localizedDescription)
            return
        }

        phase = .processing
        let context = targetContext
        let restoreClipboard = Prefs.restoreClipboard

        Task {
            defer { try? FileManager.default.removeItem(at: recording.url) }
            do {
                let audio = try Data(contentsOf: recording.url)
                let result = try await pipeline.run(
                    audio: audio,
                    filename: "speech.m4a",
                    mimeType: "audio/mp4",
                    audioSeconds: recording.duration,
                    context: context
                )
                lastResult = result
                try? history.append(result)

                if !result.finalText.isEmpty {
                    await Paster.paste(result.finalText, restoreClipboard: restoreClipboard)
                }
                if let formatError = result.formatError {
                    phase = .error("整形に失敗したため文字起こしをそのまま入力しました(\(formatError))")
                } else {
                    phase = .idle
                }
            } catch {
                phase = .error(error.localizedDescription)
            }
        }
    }

    private func makePipeline() throws -> DictationPipeline {
        let openAIKey = KeychainStore.get(.openAI) ?? ""
        guard !openAIKey.isEmpty else { throw VoiceCoreError.missingAPIKey("OpenAI") }
        let transcriber = OpenAITranscriber(apiKey: openAIKey, model: Prefs.transcribeModel)

        var formatter: (any TextFormatter)?
        if Prefs.formattingEnabled {
            let anthropicKey = KeychainStore.get(.anthropic) ?? ""
            guard !anthropicKey.isEmpty else { throw VoiceCoreError.missingAPIKey("Anthropic") }
            formatter = AnthropicFormatter(apiKey: anthropicKey, model: Prefs.formatModel)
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
        accessibilityTrusted = Paster.isTrusted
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
