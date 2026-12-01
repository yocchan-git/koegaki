# VoiceInput(プロトタイプ)

どのアプリでも、話した内容を「そのまま送れる日本語」に清書して入力するmacOSメニューバーアプリ。

- ⌃⌥Space で録音 → OpenAIで文字起こし → Claudeで清書 → 前面アプリに貼り付け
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
2. アクセシビリティの許可を求められたら、システム設定で VoiceInput をオンにする(貼り付けとChatwork/GitHubの判定に必要)
3. 何かのテキスト欄で ⌃⌥Space を押して話し、もう一度押す。初回はマイクの許可を求められる

再ビルドするとアクセシビリティの許可が外れることがあります。その場合は、システム設定で一度削除して追加し直すか、`build.sh` の冒頭にある `SIGN_IDENTITY` の説明を参照してください。

## 使い方

- **短押し**: 録音開始 → もう一度押すと停止して入力
- **長押し**: 押している間だけ録音し、離すと入力
- 文体・入力先のルール・用語辞書は、メニュー「文体・辞書の設定ファイルを開く」で `config.json` を編集し、「再読み込み」で反映
- 履歴は `~/Library/Application Support/VoiceInput/history.jsonl`(整形前後のテキストと所要時間)

## 開発

```sh
swift build
swift test
```
