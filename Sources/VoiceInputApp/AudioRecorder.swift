import AVFoundation
import Foundation

/// メインスレッド(AppState)からだけ使う
final class AudioRecorder {
    struct Recording {
        let url: URL
        let duration: TimeInterval
    }

    enum RecorderError: LocalizedError {
        case failedToStart
        var errorDescription: String? { "マイクの録音を開始できませんでした" }
    }

    /// 1回の録音の上限(秒)。この時間に達したら AppState が通常の停止処理を呼ぶ
    static let maxDuration: TimeInterval = 300
    /// 上限の何秒前に知らせるか
    static let warningLeadTime: TimeInterval = 30

    private var recorder: AVAudioRecorder?
    private var startedAt: Date?

    static var permission: AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .audio)
    }

    static func requestPermission() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    func start() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("voiceinput-\(UUID().uuidString).m4a")
        // 音声認識には16kHzモノラルで十分。ファイルが小さいほどアップロードが速い
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
        ]
        let recorder = try AVAudioRecorder(url: url, settings: settings)
        // 実際の停止は AppState のタイマーが行う。ここは保険(AppState が止め損ねても無限に録らない)
        guard recorder.record(forDuration: Self.maxDuration + 10) else { throw RecorderError.failedToStart }
        self.recorder = recorder
        startedAt = Date()
    }

    func stop() -> Recording? {
        guard let recorder, let startedAt else { return nil }
        let duration = min(Date().timeIntervalSince(startedAt), Self.maxDuration)
        recorder.stop()
        self.recorder = nil
        self.startedAt = nil
        return Recording(url: recorder.url, duration: duration)
    }
}
