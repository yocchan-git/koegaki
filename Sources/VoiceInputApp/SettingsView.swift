import AppKit
import AVFoundation
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var state: AppState

    @State private var openAIKey = KeychainStore.get(.openAI) ?? ""
    @State private var anthropicKey = KeychainStore.get(.anthropic) ?? ""
    @State private var savedMessage: String?

    @AppStorage(Prefs.Key.transcribeModel) private var transcribeModel = Prefs.defaultTranscribeModel
    @AppStorage(Prefs.Key.formatModel) private var formatModel = Prefs.defaultFormatModel
    @AppStorage(Prefs.Key.formattingEnabled) private var formattingEnabled = true
    @AppStorage(Prefs.Key.restoreClipboard) private var restoreClipboard = true

    var body: some View {
        Form {
            Section("APIキー(キーチェーンに保存)") {
                SecureField("OpenAI(文字起こし)", text: $openAIKey)
                SecureField("Anthropic(整形)", text: $anthropicKey)
                HStack {
                    Button("保存") { saveKeys() }
                    if let savedMessage {
                        Text(savedMessage).foregroundStyle(.secondary)
                    }
                }
            }

            Section("モデル") {
                TextField("文字起こしモデル", text: $transcribeModel)
                TextField("整形モデル", text: $formatModel)
                Toggle("LLMで整形する(オフなら文字起こしをそのまま入力)", isOn: $formattingEnabled)
            }

            Section("入力") {
                Toggle("貼り付け後にクリップボードを元に戻す", isOn: $restoreClipboard)
                Text("⌃⌥Space：短く押すと録音開始、もう一度押すと停止。長押しすると、押している間だけ録音します。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("権限") {
                LabeledContent("マイク", value: micStatusText)
                LabeledContent("アクセシビリティ", value: state.accessibilityTrusted ? "許可済み" : "未許可")
                if !state.accessibilityTrusted {
                    Button("システム設定を開く") { Paster.openAccessibilitySettings() }
                }
                Button("権限の状態を更新") { state.refreshPermissions() }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .onAppear {
            // メニューバー常駐アプリなので、設定画面を前面に出す
            NSApp.activate(ignoringOtherApps: true)
            state.refreshPermissions()
        }
    }

    private var micStatusText: String {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return "許可済み"
        case .notDetermined: return "未確認(初回の録音時に確認されます)"
        default: return "拒否(システム設定 > プライバシーとセキュリティ > マイク)"
        }
    }

    private func saveKeys() {
        let ok = KeychainStore.set(openAIKey, for: .openAI) && KeychainStore.set(anthropicKey, for: .anthropic)
        savedMessage = ok ? "保存しました" : "保存に失敗しました"
    }
}
