import AppKit
import SwiftUI

struct MenuView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        Text(state.phase.label)
        Text("右⌘を押している間だけ録音(⌃⌥Spaceでも可)")
        if case .error = state.phase {
            Button("エラー表示を消す") { state.clearError() }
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

        Divider()
        Button("終了") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
