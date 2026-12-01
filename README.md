# VoiceInput(プロトタイプ)

どのアプリでも、話した内容を「そのまま送れる日本語」に清書して入力するmacOSメニューバーアプリ。

- 右⌘を押している間だけ録音(⌃⌥Spaceでも可)→ OpenAIで文字起こし → Claudeで清書 → 前面アプリに貼り付け
- 入力先(Chatwork / GitHub / LINE / ターミナルなど)に合わせて文体を切り替える

仕様は [SPEC.md](SPEC.md)、AIエージェント向けの実装規約は [AGENTS.md](AGENTS.md)。

## 必要なもの

- macOS 14以降、Xcode(`swift test` に必要)
- OpenAIのAPIキー(文字起こし)と、AnthropicのAPIキー(清書)

## ビルドと起動

```sh
./scripts/build.sh
open build/VoiceInput.app
```

## 初回セットアップ

1. メニューバーのマイクのアイコン → 「設定…」で2つのAPIキーを入れて保存
2. アクセシビリティの許可を求められたら、システム設定で VoiceInput をオンにする(貼り付け、右⌘長押しの検出、Chatwork/GitHubの判定に必要)
3. 何かのテキスト欄で右⌘を押したまま話し、離す。初回はマイクの許可を求められる

再ビルドするとアクセシビリティの許可が外れることがあります。アドホック署名だと再ビルドのたびに署名が変わるためです。これを防ぐには、署名用の証明書を一度だけ作ります。

1. キーチェーンアクセス(`/System/Library/CoreServices/Applications/Keychain Access.app`)を開く
2. メニュー「キーチェーンアクセス」→「証明書アシスタント」→「証明書を作成…」を選ぶ
3. 名前に `VoiceInput Local Signing`、固有名のタイプに「自己署名ルート」、証明書のタイプに「コード署名」を選んで「作成」する

- 証明書はこの Mac の中にだけ残ります。Apple には何も送られず、Apple ID も費用も要りません
- `./scripts/build.sh` は、この証明書があれば自動で使います(実行時に「署名: VoiceInput Local Signing」と表示されます)
- 署名が切り替わった最初の1回だけ、システム設定のアクセシビリティから VoiceInput を一度削除して追加し直してください。以降は再ビルドしても許可が維持されます

Apple Development 証明書を使う場合は、`SIGN_IDENTITY` を指定します(`build.sh` の冒頭を参照)。

    SIGN_IDENTITY="Apple Development: Your Name (XXXXXXXXXX)" ./scripts/build.sh

## 使い方

- **右⌘の長押し(メイン)**: 押している間だけ録音し、離すと入力。⌘Cなど他のキーを一緒に押すと取り消し
- **⌃⌥Space(サブ)**: 短押しで録音開始 → もう一度押すと停止して入力。長押しなら押している間だけ録音
- アクセシビリティ未許可で貼り付けできなかった場合は、結果をクリップボードに残し、メニューに表示します
- 文体・入力先のルール・用語辞書は、メニュー「文体・辞書の設定ファイルを開く」で `config.json` を編集し、「再読み込み」で反映
- 履歴は `~/Library/Application Support/VoiceInput/history.jsonl`(整形前後のテキストと所要時間)

## 開発

```sh
swift build
swift test
```
