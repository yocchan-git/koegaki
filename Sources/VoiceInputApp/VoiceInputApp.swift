import SwiftUI

@main
struct VoiceInputApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        // 設定フォルダやキーチェーンを使う前に、旧VoiceInputのデータを引き継ぐ
        MainActor.assumeIsolated { Migration.runOnce() }
    }

    private var state: AppState { appDelegate.state }

    var body: some Scene {
        MenuBarExtra {
            MenuView()
                .environmentObject(state)
        } label: {
            // state は @StateObject ではないので、変化を監視するビューを挟む(アイコンと残り時間を更新するため)
            MenuBarLabel(state: state)
        }

        Settings {
            SettingsView()
                .environmentObject(state)
        }
    }
}

private struct MenuBarLabel: View {
    @ObservedObject var state: AppState

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: state.phase.symbolName)
            if let warning = state.recordingWarning {
                Text(warning)
            }
        }
    }
}
