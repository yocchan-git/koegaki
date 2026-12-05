import AppKit
import AVFoundation
import SwiftUI
import VoiceCore

struct SettingsView: View {
    @EnvironmentObject private var state: AppState

    @State private var openAIKey = KeychainStore.get(.openAI) ?? ""
    @State private var anthropicKey = KeychainStore.get(.anthropic) ?? ""
    @State private var savedMessage: String?
    @State private var linkInput = ""
    @State private var linkCode: KoegakiLinkCode?
    @State private var accountMessage: String?
    @State private var busy = false

    @AppStorage(Prefs.Key.backend) private var backend = Prefs.defaultBackend.rawValue

    @AppStorage(Prefs.Key.transcribeModel) private var transcribeModel = Prefs.defaultTranscribeModel
    @AppStorage(Prefs.Key.formatModel) private var formatModel = Prefs.defaultFormatModel
    @AppStorage(Prefs.Key.formattingEnabled) private var formattingEnabled = true
    @AppStorage(Prefs.Key.restoreClipboard) private var restoreClipboard = true

    var body: some View {
        Form {
            Section("使い方") {
                Picker("使い方", selection: $backend) {
                    Text("Koegaki").tag(Prefs.Backend.koegaki.rawValue)
                    Text("自分のAPIキー").tag(Prefs.Backend.ownKeys.rawValue)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text(backend == Prefs.Backend.ownKeys.rawValue
                     ? "OpenAI・Anthropicのキーを入れて、無料で直接使います。"
                     : "APIキーは不要です。月980円(税込)、7日間無料、週2.5時間まで。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            if backend == Prefs.Backend.ownKeys.rawValue {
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
                }
            } else if state.loggedIn {
                loggedInSection
            } else {
                loggedOutSection
            }

            Section("整形") {
                Toggle("LLMで整形する(オフなら文字起こしをそのまま入力)", isOn: $formattingEnabled)
            }

            Section("入力") {
                Picker("録音キー", selection: Binding(
                    get: { state.recordingKey },
                    set: { state.setRecordingKey($0) }
                )) {
                    ForEach(Prefs.RecordingKey.allCases, id: \.self) { key in
                        Text(key.label).tag(key)
                    }
                }
                .pickerStyle(.segmented)
                Text("選んだキーを押している間だけ録音します(他のキーを一緒に押すと取り消し)。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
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

    // MARK: - Koegaki

    @ViewBuilder
    private var loggedOutSection: some View {
        Section("Koegaki") {
            Button("7日間無料で始める") { state.startCheckout() }
            Text("ブラウザで登録すると、このアプリに自動でログインします。")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        Section("別のMacで使っている場合") {
            TextField("コード", text: $linkInput)
                .autocorrectionDisabled()
            HStack {
                Button("つなぐ") { connect() }
                    .disabled(busy || linkInput.trimmingCharacters(in: .whitespaces).isEmpty)
                if let accountMessage {
                    Text(accountMessage).foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private var loggedInSection: some View {
        Section("Koegaki") {
            if let account = state.account {
                LabeledContent("メール", value: account.email ?? "-")
                LabeledContent("状態", value: account.status.label)
                LabeledContent("今週の残り時間", value: account.remainingText)
                if let reset = account.resetDateText {
                    LabeledContent("リセット", value: reset)
                }
            } else if let error = state.accountError {
                Text(error).foregroundStyle(.secondary)
            } else {
                Text("アカウント情報を取得中…").foregroundStyle(.secondary)
            }
            if let error = state.accountError, state.account != nil {
                Text(error).foregroundStyle(.secondary)
            }
            Button("更新") { Task { await state.refreshAccount() } }
        }
        Section {
            Button("契約の管理(解約・カード変更)") { openPortal() }
                .disabled(busy)
            Button("別のMacで使うためのコードを表示") { showLinkCode() }
                .disabled(busy)
            if let linkCode {
                LabeledContent("コード", value: linkCode.code)
                    .textSelection(.enabled)
                if let expires = linkCode.expiresAt {
                    Text("有効期限: \(expires.formatted(.dateTime.month().day().hour().minute().locale(Locale(identifier: "ja_JP"))))")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            if let accountMessage {
                Text(accountMessage).foregroundStyle(.secondary)
            }
            Button("ログアウト") {
                Task {
                    await state.logout()
                    linkCode = nil
                    accountMessage = nil
                }
            }
            .disabled(busy)
        }
    }

    private func connect() {
        busy = true
        accountMessage = nil
        Task {
            defer { busy = false }
            do {
                try await state.link(code: linkInput)
                linkInput = ""
            } catch {
                accountMessage = error.localizedDescription
            }
        }
    }

    private func openPortal() {
        busy = true
        accountMessage = nil
        Task {
            defer { busy = false }
            do { try await state.openPortal() } catch { accountMessage = error.localizedDescription }
        }
    }

    private func showLinkCode() {
        busy = true
        accountMessage = nil
        Task {
            defer { busy = false }
            do { linkCode = try await state.makeLinkCode() } catch { accountMessage = error.localizedDescription }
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
        let ok = state.saveAPIKeys(openAI: openAIKey, anthropic: anthropicKey)
        savedMessage = ok ? "保存しました" : "保存に失敗しました"
    }
}
