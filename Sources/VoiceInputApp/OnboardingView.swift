import AppKit
import AVFoundation
import SwiftUI
import VoiceCore

@MainActor
enum OnboardingWindow {
    static let id = "onboarding"

    /// アプリ自身が開いたかどうか。SwiftUI が起動時に自動で開いたり、前回の状態から復元したりした場合と区別する
    private(set) static var isRequested = false

    static func open(with openWindow: OpenWindowAction) {
        isRequested = true
        // 単一Windowのビューは閉じても生き残り、前回のステップが残る。世代を進めて作り直させる
        OnboardingSession.shared.generation += 1
        openWindow(id: id)
        NSApp.activate(ignoringOtherApps: true)
    }

    static func close() {
        let window = NSApp.windows.first { $0.identifier?.rawValue.contains(id) == true } ?? NSApp.keyWindow
        window?.close()
    }
}

/// オンボーディングを開くたびに最初から始めるための世代管理。
/// `generation` が変わると `OnboardingContainer` が `OnboardingView` を作り直し、@State がすべて初期化される
@MainActor
final class OnboardingSession: ObservableObject {
    static let shared = OnboardingSession()
    @Published var generation = 0
}

/// Window のシーンに置く入れ物。世代を `id` にして、開き直すたびに新しいビューにする
struct OnboardingContainer: View {
    @ObservedObject private var session = OnboardingSession.shared

    var body: some View {
        OnboardingView()
            .id(session.generation)
    }
}

/// 初回起動時の設定ガイド。「続ける」を押していくだけで使える状態にする
struct OnboardingView: View {
    @EnvironmentObject private var state: AppState
    @State private var step = 1

    private static let stepCount = 5

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("\(step)/\(Self.stepCount)")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)

            Group {
                switch step {
                case 1: WelcomeStep(next: next)
                case 2: MicrophoneStep(next: next)
                case 3: AccessibilityStep(next: next)
                case 4: BackendStep(next: next)
                default: TryStep()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(24)
        .frame(width: 500, height: 420, alignment: .topLeading)
        .onAppear {
            // 初期設定が済んでいるのに、頼んでいないのに開いた(起動時の自動表示・復元)場合は閉じる
            if Prefs.onboardingCompleted && !OnboardingWindow.isRequested {
                DispatchQueue.main.async { OnboardingWindow.close() }
                return
            }
            // メニューバー常駐アプリなので、前面に出す(最初から始めるのは OnboardingContainer が作り直すことで保証する)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func next() {
        if step < Self.stepCount { step += 1 }
    }
}

// MARK: - 共通の部品

private struct StepLayout<Content: View, Buttons: View>: View {
    let title: String
    @ViewBuilder var content: Content
    @ViewBuilder var buttons: Buttons

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.title2.bold())
            content
            Spacer(minLength: 0)
            HStack {
                Spacer()
                buttons
            }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct PrimaryButton: View {
    let title: String
    var disabled = false
    let action: () -> Void

    init(_ title: String = "続ける", disabled: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.disabled = disabled
        self.action = action
    }

    var body: some View {
        Button(title, action: action)
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(disabled)
    }
}

private func note(_ text: String) -> some View {
    Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
}

private func checkmark(_ text: String) -> some View {
    Label(text, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
}

// MARK: - 1. ようこそ

private struct WelcomeStep: View {
    let next: () -> Void

    var body: some View {
        StepLayout(title: "Koegakiへようこそ") {
            Text("右⌘を押して話すと、整った日本語が入力されます。")
            Text("あと数分で使えるようになります。「続ける」を押していってください。")
                .foregroundStyle(.secondary)
        } buttons: {
            PrimaryButton(action: next)
        }
    }
}

// MARK: - 2. マイク

private struct MicrophoneStep: View {
    let next: () -> Void
    @State private var status = AudioRecorder.permission

    var body: some View {
        StepLayout(title: "マイクを許可します") {
            Text("話した内容を録音するために、マイクを使います。")
            switch status {
            case .authorized:
                checkmark("マイクは許可されています")
            case .notDetermined:
                Button("マイクを許可する") {
                    Task {
                        _ = await AudioRecorder.requestPermission()
                        status = AudioRecorder.permission
                    }
                }
            default:
                note("マイクが許可されていません。システム設定で Koegaki をオンにしてください。")
                Button("システム設定のマイクを開く") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        } buttons: {
            if status != .authorized {
                Button("あとで", action: next)
            }
            PrimaryButton(action: next)
        }
        .onAppear { status = AudioRecorder.permission }
        // 設定アプリで切り替えて戻ってきたときに反映する
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = AudioRecorder.permission
        }
    }
}

// MARK: - 3. アクセシビリティ

private struct AccessibilityStep: View {
    @EnvironmentObject private var state: AppState
    let next: () -> Void
    @State private var advanced = false

    var body: some View {
        StepLayout(title: "アクセシビリティを許可します") {
            Text("右⌘の検出と、入力先への自動での貼り付けに必要です。")
            if state.accessibilityTrusted {
                checkmark("アクセシビリティは許可されています")
            } else {
                Button("システム設定を開く") {
                    Paster.promptForAccessibility()
                    Paster.openAccessibilitySettings()
                }
                VStack(alignment: .leading, spacing: 4) {
                    note("・一覧に古い \"VoiceInput\" があれば削除してください。")
                    note("・オンにしても反応しない場合は、一度削除して追加し直してください。")
                    note("許可すると、自動で次へ進みます。")
                }
                .font(.caption)
            }
        } buttons: {
            if !state.accessibilityTrusted {
                Button("あとで", action: next)
            }
            PrimaryButton(action: next)
        }
        // 1秒ごとに確かめ、許可されたら自動で次へ進む(画面を離れるとタスクは止まる)
        .task {
            while !Task.isCancelled {
                state.refreshPermissions()
                if Paster.isTrusted {
                    guard !advanced else { return }
                    advanced = true
                    // ✓を一瞬見せてから進む
                    try? await Task.sleep(nanoseconds: 700_000_000)
                    if !Task.isCancelled { next() }
                    return
                }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }
}

// MARK: - 4. 使い方を選ぶ

private struct BackendStep: View {
    @EnvironmentObject private var state: AppState
    let next: () -> Void

    private enum Choice: Hashable {
        case trial, ownKeys, link
    }

    @State private var choice: Choice = Self.defaultChoice()
    @State private var waitingForLogin = false
    @State private var forceChoose = false
    @State private var openAIKey = KeychainStore.get(.openAI) ?? ""
    @State private var anthropicKey = KeychainStore.get(.anthropic) ?? ""
    @State private var linkInput = ""
    @State private var message: String?
    @State private var busy = false

    private static func hasSavedKeys() -> Bool {
        !(KeychainStore.get(.openAI) ?? "").isEmpty && !(KeychainStore.get(.anthropic) ?? "").isEmpty
    }

    private static func defaultChoice() -> Choice {
        Prefs.backend == .ownKeys && hasSavedKeys() ? .ownKeys : .trial
    }

    private var alreadySetUp: Bool {
        !forceChoose && (state.loggedIn || Self.hasSavedKeys())
    }

    var body: some View {
        StepLayout(title: "使い方を選びます") {
            if alreadySetUp {
                if state.loggedIn {
                    checkmark("Koegakiにログイン済みです")
                } else {
                    checkmark("APIキーは保存済みです")
                }
                Button("別の方法を選ぶ") { forceChoose = true }
                    .buttonStyle(.link)
            } else {
                chooser
            }
        } buttons: {
            if !alreadySetUp {
                Button("あとで", action: next)
            }
            PrimaryButton(disabled: busy || waitingForLogin && choice == .trial, action: proceed)
        }
        // ブラウザでの登録が終わってログインできたら、自動で次へ進む
        .onChange(of: state.loggedIn) { _, loggedIn in
            if loggedIn && (waitingForLogin || choice == .link) { next() }
        }
    }

    @ViewBuilder
    private var chooser: some View {
        Picker("", selection: $choice) {
            Text("7日間無料で始める(月980円、週2.5時間まで)").tag(Choice.trial)
            Text("自分のAPIキーを使う(無料・オープンソース版)").tag(Choice.ownKeys)
            Text("別のMacで使っている").tag(Choice.link)
        }
        .pickerStyle(.radioGroup)
        .labelsHidden()
        .onChange(of: choice) { _, _ in message = nil }

        switch choice {
        case .trial:
            if waitingForLogin {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("ブラウザで登録が終わると、自動でここに戻ります")
                }
                Button("ブラウザをもう一度開く") { state.startCheckout() }
                    .buttonStyle(.link)
            } else {
                note("「続ける」でブラウザが開きます。")
            }
        case .ownKeys:
            SecureField("OpenAI(文字起こし)", text: $openAIKey)
            SecureField("Anthropic(整形)", text: $anthropicKey)
            note("キーはこのMacのキーチェーンにだけ保存されます。")
        case .link:
            TextField("別のMacで表示したコード", text: $linkInput)
                .autocorrectionDisabled()
            note("別のMacの設定画面で「別のMacで使うためのコードを表示」を押してください。")
        }
        if let message {
            Text(message).font(.callout).foregroundStyle(.red)
        }
    }

    private func proceed() {
        if alreadySetUp {
            next()
            return
        }
        message = nil
        switch choice {
        case .trial:
            waitingForLogin = true
            state.startCheckout()
        case .ownKeys:
            let openAI = openAIKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let anthropic = anthropicKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !openAI.isEmpty, !anthropic.isEmpty else {
                message = "OpenAIとAnthropicのキーを入力してください"
                return
            }
            guard state.saveAPIKeys(openAI: openAI, anthropic: anthropic) else {
                message = "キーチェーンに保存できませんでした"
                return
            }
            Prefs.backend = .ownKeys
            next()
        case .link:
            busy = true
            Task {
                defer { busy = false }
                do {
                    // 成功すると loggedIn が変わり、onChange で次へ進む
                    try await state.link(code: linkInput)
                    linkInput = ""
                } catch {
                    message = error.localizedDescription
                }
            }
        }
    }
}

// MARK: - 5. 試してみる

private struct TryStep: View {
    @EnvironmentObject private var state: AppState
    @State private var baseline: Date?
    @State private var succeeded = false

    var body: some View {
        StepLayout(title: "試してみましょう") {
            Text("テキストエディットやメモを開き、\(state.recordingKey.label)を押したまま話して、離してください。")
            if succeeded {
                checkmark("できました!")
            } else if state.phase == .processing {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("入力しています…")
                }
            }
            if case .error(let message) = state.phase {
                Text(message).font(.callout).foregroundStyle(.red)
            }
            HStack {
                Text("録音キー").font(.callout).foregroundStyle(.secondary)
                Picker("録音キー", selection: Binding(
                    get: { state.recordingKey },
                    set: { state.setRecordingKey($0) }
                )) {
                    ForEach(Prefs.RecordingKey.allCases, id: \.self) { key in
                        Text(key.label).tag(key)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 120)
            }
        } buttons: {
            PrimaryButton("完了") {
                Prefs.onboardingCompleted = true
                OnboardingWindow.close()
            }
        }
        .onAppear { baseline = state.lastResult?.date }
        .onChange(of: state.lastResult) { _, result in
            // この画面を開いたあとに新しい結果が出たら成功
            if let result, result.date != baseline { succeeded = true }
        }
    }
}
