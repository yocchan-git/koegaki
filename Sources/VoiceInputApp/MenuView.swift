import AppKit
import SwiftUI
import VoiceCore

struct MenuView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.openWindow) private var openWindow
    let updater: Updater
    @AppStorage(Prefs.Key.backend) private var backend = Prefs.defaultBackend.rawValue

    var body: some View {
        Text(state.phase.label(recordingKey: state.recordingKey))
        if let warning = state.recordingWarning {
            Text("⏱ \(warning)(上限に達すると自動で入力します)")
        }
        Text("\(state.recordingKey.label)を押している間だけ録音(⌃⌥Spaceでも可)")
        if let notice = state.notice {
            Text(notice)
        }
        if backend == Prefs.Backend.koegaki.rawValue {
            if !state.loggedIn {
                Text("設定画面からKoegakiを始めてください")
            } else if let account = state.account {
                Text(account.remainingText)
            }
        }
        if case .error = state.phase {
            Button("エラー表示を消す") { state.clearError() }
        }

        if state.failedRecording != nil {
            Divider()
            Button("直前の録音を送り直す") { state.retryFailedRecording() }
                .disabled(state.phase == .processing || state.phase == .recording)
        }

        if let result = state.lastResult {
            Divider()
            Text("直前: \(result.profileName)(\(result.appName.isEmpty ? "不明なアプリ" : result.appName))")
            Button("直前の結果をコピー") { state.copyToClipboard(result.finalText) }
            Button("直前の文字起こし(整形前)をコピー") { state.copyToClipboard(result.rawTranscript) }
        }

        Divider()
        if !state.accessibilityTrusted {
            Button("⚠️ アクセシビリティを許可する…") { Paster.openAccessibilitySettings() }
        }
        if let configError = state.configError {
            Text("⚠️ \(configError)")
        }
        Button("文体・辞書の設定ファイルを開く") { NSWorkspace.shared.open(ConfigStore.configURL) }
        Button("設定ファイルを再読み込み") { state.reloadConfig() }
        Button("履歴フォルダを開く") { NSWorkspace.shared.open(ConfigStore.directory) }
        SettingsLink {
            Text("設定…")
        }
        .keyboardShortcut(",")
        Button("アップデートを確認…") { updater.checkForUpdates() }
            .disabled(!updater.isConfigured)
        Button("初期設定をやり直す…") {
            openWindow(id: OnboardingWindow.id)
            NSApp.activate(ignoringOtherApps: true)
        }

        Divider()
        Button("終了") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
