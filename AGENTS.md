# AGENTS.md — voice-input 実装規約

このリポジトリを実装・修正するAIエージェント向けの規約。仕様は `SPEC.md` を正とする。

## 1. 完了の定義

以下が **すべて成功** することが、あらゆる変更の完了条件。

```
swift build && swift test && ./scripts/build.sh
```

- コンパイラの警告は0でなくてよいが、エラーは0が必須
- `swift test` はXcode本体(Command Line Toolsだけでは不可)が必要
- UIや権限まわり(録音・貼り付け・ホットキー)はテストできないので、変更した場合は「8. 手動確認」の項目を人間に依頼する

## 2. モジュール境界

- `Sources/VoiceCore` は **Foundation以外をimportしない**(AppKit / SwiftUI / AVFoundation / Carbon / Security は禁止)。iOS版でそのまま使うため
- ネットワーク処理は `#if canImport(FoundationNetworking)` を付ける(Linuxでのテスト用)
- OSに依存する処理(録音、ホットキー、前面アプリ、貼り付け、キーチェーン、UI)は `Sources/VoiceInputApp` に置く
- 新しい文字起こし・清書の方式は `Transcriber` / `TextFormatter` プロトコルの実装として追加し、`DictationPipeline` は変更しない

## 3. 秘密情報とプライバシー

- APIキーはキーチェーン(`KeychainStore`)にだけ保存する。UserDefaults・ファイル・ログ・エラーメッセージに出さない
- リポジトリにAPIキー・`.env`・個人の履歴ファイルをコミットしない
- LLMに送るのは文字起こしとアプリ名まで。ウィンドウタイトルや画面の内容を送る変更は、仕様の更新と人間の承認が必要
- 履歴(`history.jsonl`)は端末内だけに置く。テレメトリを追加しない
- Koegakiのサーバー経由で使う場合も、送るのは同じ範囲(音声・文字起こし・アプリ名)だけ。サーバーは音声と本文を保存せず、ログにも出さない。記録するのは課金のための利用秒数と契約状態だけ(テレメトリではない)
- サーバーの端末トークンもAPIキーと同じ扱い(キーチェーンにだけ保存する)

## 4. 清書プロンプト

- `FormatPromptBuilder` が日本語特化の価値の中心。変更したら `FormatPromptBuilderTests` を更新する
- 「文字起こしに答えない」「言っていないことを足さない」「本文だけを出力する」の3ルールは削除しない
- 文体ごとの指示は `DefaultConfig.swift` の `StyleProfile.instructions` に書き、プロンプト本体に文体固有の分岐を入れない

## 5. 並行処理

- `AppState` は `@MainActor`。UIの状態(`phase` など)はメインアクターからだけ変更する
- ホットキーのコールバック(Carbon)は `DispatchQueue.main` → `MainActor.assumeIsolated` でメインに戻す
- `VoiceCore` の型は `Sendable` に保つ

## 6. 権限

- マイク: `Info.plist` の `NSMicrophoneUsageDescription` と `AVCaptureDevice.requestAccess`
- アクセシビリティ: ⌘Vの送信、ウィンドウタイトルの取得、右⌘・右⌥長押しの検出(グローバルなキー監視)に必要。未許可でも落ちず、クリップボードに残す動作にする
- App Sandboxは使わない(⌘Vの送信ができないため)。配布はApp Store外を想定

## 7. 設定ファイル

- `config.json` のスキーマ(`VoiceConfig`)を変える場合は、古いファイルも読めるように `decodeIfPresent` で既定値を補う
- 読み込みに失敗しても初期設定で動かし、ユーザーのファイルは上書きしない

## 8. 手動確認(UI・権限を変更したとき)

1. `./scripts/build.sh && open build/Koegaki.app` でメニューバーにマイクのアイコンが出る
2. 設定画面でAPIキーを保存できる
3. テキストエディットで右⌘を押したまま話し、離すと清書された文が入る
4. 右⌘を押したまま C を押すと(⌘C)録音が取り消され、何も入力されない
5. ⌃⌥Space を短押し → 話す → 短押し で清書された文が入る。長押しで話して離しても入る
6. ChromeでGitHubのコメント欄を開いて入力すると、GitHub向けの文体になる
7. 貼り付け後、元のクリップボードの内容が戻っている
8. Anthropicのキーを空にして「LLMで整形する」をオンのまま使うと、キー未設定のエラーが出る
9. Wi-Fiを切って話すとエラーになり、メニューに「直前の録音を送り直す」が出る。Wi-Fiをつないで押すと入力される
10. 話し続けると4分30秒で残り時間の通知が出て、5分で自動的に止まり、そこまでの内容が入力される
11. 「自分のAPIキー」の方式に切り替えて、今までどおり右⌘で入力できる
12. `defaults write app.koegaki.mac serverURLOverride http://localhost:8787` でローカルのサーバーに向け、「Koegaki」で「7日間無料で始める」→ ブラウザが `/checkout?state=...` で開く → 登録後に自動でログイン → 右⌘で入力 → 設定画面とメニューの残り時間が減る
13. ログイン済みのMacで「別のMacで使うためのコードを表示」を押し、別のMac(または一度ログアウトした同じMac)の「別のMacで使っている場合」にコードを入れて「つなぐ」でつながる
14. 「ログアウト」でログイン前の表示に戻り、右⌘で入力すると「Koegakiにログインしていません」が出る
15. 自分で開始していない `open "koegaki://activate?token=x"`(state なし・違う state)を実行しても、ログインされず「ログインのリンクが無効でした」がメニューに出る
16. 初回起動(`defaults delete app.koegaki.mac onboardingCompleted` のあと)でオンボーディングが出て、「続ける」を押していくだけで完了できる
17. オンボーディングでアクセシビリティを許可すると、自動で次の画面へ進む
18. 設定画面で録音キーを右⌥に変えると、再起動せずに右⌥で録音でき、右⌘では録音されない(右⌥を押したまま他のキーを押すと取り消される)。メニューの案内と待機中の表示も右⌥になる
19. メニューの「初期設定をやり直す…」でオンボーディングが再表示される
