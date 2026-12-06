# Koegaki(声書き)

どのアプリでも、話した内容を「そのまま送れる日本語」に清書して入力する、macOS のメニューバーアプリです。オープンソース(MIT)で、自分の API キーを入れれば無料で使えます。

話した内容(文字起こしそのまま)と、Koegaki が入力する文の例:

| 話した内容 | Koegaki の入力(入力先: Chatwork) |
|---|---|
| えーと、お疲れさまです、あのー、昨日の件なんですけど、えっと、資料は今日の夕方、あ、いや、明日の午前中までに送ります | お疲れさまです。昨日の件ですが、資料は明日の午前中までに送ります。 |

- 右⌘(または右⌥)を押している間だけ録音 → OpenAI で文字起こし → Claude で清書 → 前面のアプリに貼り付け
- 入力先(Chatwork / GitHub / LINE / ターミナルなど)に合わせて文体を自動で切り替える

仕様は [SPEC.md](SPEC.md)、実装規約は [AGENTS.md](AGENTS.md)、コントリビュートは [CONTRIBUTING.md](CONTRIBUTING.md)。

## ダウンロード

- [GitHub Releases](https://github.com/<OWNER>/koegaki/releases) から最新の `Koegaki-<バージョン>.dmg` をダウンロードします(`<OWNER>` は公開時に決まります)
- 紹介ページ: <https://koegaki.pages.dev>

動作環境: macOS 14 以降(Apple シリコン・Intel どちらも可)。

### インストールの注意

個人開発のため、Apple の有料の公証(Developer ID)を付けていません。そのため、**初回だけ**「このまま開く」の操作が必要です。DMG を開いて Koegaki を「アプリケーション」にドラッグし、初回起動の手順は [インストール手順](https://koegaki.pages.dev/install.html) をご覧ください。2回目以降は普通に開けます。アップデートは、アプリの中から「アップデートを確認…」で行えます(Sparkle)。

## 使い方

初回起動時の案内に沿って「続ける」を押していくと、マイクとアクセシビリティの許可、使い方の選択まで終わります(メニューの「初期設定をやり直す…」でいつでも再表示)。

- **右⌘を押して話す**: 右⌘を押している間だけ録音し、離すと入力します。⌘C など他のキーを一緒に押すと取り消し(何も入力しません)。設定で右⌥に変えられます
- **⌃⌥Space(サブ)**: 短く押すと録音開始、もう一度押すと停止して入力。長押しなら押している間だけ録音します
- 1回の録音は最長5分です。残り30秒でメニューバーと音で知らせます
- アクセシビリティが未許可で貼り付けできなかった場合は、結果をクリップボードに残し、メニューに表示します。失敗した録音は「直前の録音を送り直す」で再送できます

### 文体の自動切り替え

録音を始めたときの前面アプリ(アプリ名・バンドルID、ブラウザならウィンドウタイトル)で文体を選びます。初期の文体は、標準 / ビジネスチャット(Chatwork・Slack)/ GitHub / カジュアル(LINE・メッセージ)/ AIへの指示(ターミナル・Cursor・Claude など)です。ブラウザで開いた Chatwork や GitHub の判定にはアクセシビリティの許可が必要です。

### config.json の編集

文体・入力先のルール・用語辞書は `~/Library/Application Support/Koegaki/config.json` にあります。メニューの「文体・辞書の設定ファイルを開く」で編集し、「設定ファイルを再読み込み」で反映します。壊れている場合は初期設定で動き、ファイルは上書きしません。

- `rules`: 上から順に評価し、最初に合ったものの文体を使います。条件は `appNameContains`(部分一致)・`bundleIDs`(完全一致)・`windowTitleContains`(部分一致)で、空でない条件はすべて満たす必要があります
- `dictionary`: 用語の表記を統一します。文字起こしにもヒントとして渡されます

履歴は同じフォルダの `history.jsonl`(整形前後のテキストと所要時間)に、この Mac の中だけに残ります。

## 2つの使い方

| | Koegaki(サーバー経由) | 自分の API キー |
|---|---|---|
| 料金 | 月980円(税込)、週2.5時間まで(毎週月曜0時にリセット)。**7日間無料** | 無料(OpenAI と Anthropic の API 料金は自分で払う) |
| 準備 | 設定画面で「7日間無料で始める」 | 2つのキーを用意して保存 |

### 自分の API キーで使う

1. [OpenAI](https://platform.openai.com/) の API キー(文字起こし用)と、[Anthropic](https://console.anthropic.com/) の API キー(清書用)を作ります
2. メニューバーのマイクのアイコン →「設定…」で使い方を「自分のAPIキー」にし、2つのキーを入力して保存します
3. キーは Mac のキーチェーンにだけ保存されます(設定ファイルやログには出ません)

清書をオフにする(文字起こしだけ使う)場合は、設定の「LLMで整形する」をオフにします。Anthropic のキーが空のままオンにすると、キー未設定のエラーが出ます。

## プライバシー

- **自分のキーの場合**: 音声は OpenAI へ、文字起こしとアプリ名は Anthropic へ、あなたの Mac から直接送られます。Koegaki の運営するサーバーは通りません
- **Koegaki(サーバー経由)の場合**: 音声と文字起こしは Koegaki のサーバーを通って OpenAI・Anthropic に送られます。サーバーには保存しません。サーバーが持つのは、メールアドレス・契約の状態・利用秒数だけです。サーバーのコードは公開していません
- LLM に送るのは文字起こしとアプリ名までです。**ウィンドウタイトルや画面の内容は送りません**(文体の判定にだけ使います)
- 履歴(`history.jsonl`)は Mac の中だけにあります。テレメトリ(利用状況の送信)はありません
- 録音ファイルは一時フォルダに置き、文字起こしに成功したら削除します(失敗時は再送のために最新の1件だけ残します)

## ソースからのビルド

macOS 14 以降と、Xcode 本体(`swift test` に必要。Command Line Tools だけでは足りません)が必要です。

```sh
swift build && swift test && ./scripts/build.sh
open build/Koegaki.app
```

`./scripts/build.sh` は Universal binary(arm64 + x86_64)の `build/Koegaki.app` を作り、Sparkle を同梱して署名します。Sparkle の公開鍵(`SUPublicEDKey`)が空の開発用ビルドでも、アプリは起動します(「アップデートを確認…」が使えないだけです)。

### 自己署名の証明書の作り方

再ビルドするとアクセシビリティの許可が外れることがあります。アドホック署名だと、再ビルドのたびに署名が変わるためです。これを防ぐには、署名用の証明書を一度だけ作ります。

1. キーチェーンアクセス(`/System/Library/CoreServices/Applications/Keychain Access.app`)を開く
2. メニュー「キーチェーンアクセス」→「証明書アシスタント」→「証明書を作成…」を選ぶ
3. 「デフォルトを無効にする」にチェックを入れて「続ける」
4. 名前に `Koegaki Signing`、固有名のタイプに「自己署名ルート」、証明書のタイプに「コード署名」を選ぶ
5. 有効期間(日数)を `7300` にして「作成」する
6. キーチェーンアクセスで証明書を右クリック →「書き出す」で .p12 形式にし、パスワードマネージャーに保管する。**配布後に証明書が変わると、利用者全員のアクセシビリティの許可が外れる**ため、失くさないこと

- 証明書はこの Mac の中にだけ残ります。Apple には何も送られず、Apple ID も費用も要りません
- `./scripts/build.sh` は、この証明書があれば自動で使います(実行時に「署名: Koegaki Signing」と表示されます)
- 署名が切り替わった最初の1回だけ、システム設定のアクセシビリティから Koegaki を一度削除して追加し直してください。以降は再ビルドしても許可が維持されます
- 署名の優先順位は `SIGN_IDENTITY` → `Koegaki Signing` → `VoiceInput Local Signing`(旧名)→ アドホックです。Apple Development 証明書を使う場合は `SIGN_IDENTITY="Apple Development: Your Name (XXXXXXXXXX)" ./scripts/build.sh`

## リリースの手順

配布物は GitHub Releases の DMG、更新情報(appcast.xml)は LP のサイトに置きます。

準備(最初の1回だけ):

1. 上の手順で署名用の証明書 `Koegaki Signing` を作り、.p12 をバックアップする(アドホック署名では `release.sh` が止まります)
2. `swift build` のあと、Sparkle の署名鍵を作り、バックアップする。鍵を失くすと、既存の利用者へアップデートを配れなくなります
   ```sh
   .build/artifacts/sparkle/Sparkle/bin/generate_keys
   .build/artifacts/sparkle/Sparkle/bin/generate_keys -x ~/sparkle-private-key.backup   # パスワードマネージャーなどに保管
   ```

リリースのたび:

```sh
KOEGAKI_SERVER_URL=https://<サーバーのURL> GITHUB_OWNER=<OWNER> ./scripts/release.sh 0.2.0
```

`release.sh` は、署名と鍵の確認 → バージョン・公開鍵・サーバーURLを埋め込んだビルドと署名 → `dist/Koegaki-<version>.dmg` の作成 → `generate_appcast` で appcast.xml の作成と、LP への配置(`$SITE_DIR/public/appcast.xml`。`$SITE_DIR` の既定は `../koegaki-site`)までを行い、最後に人間がやること(`gh release create` で DMG をアップロード、LP のデプロイ)をコマンド付きで表示します。公開はしません。ビルド番号は `BUILD_NUMBER` で指定できます(既定は日時)。

## 開発

```sh
swift build
swift test
```

### ログインの照合(state)

「7日間無料で始める」は、使い捨ての `state`(24時間有効)を作って `<server>/checkout?state=...` を開きます。サーバーは決済後に `koegaki://activate?token=...&state=...` を返し、アプリは `state` が一致したときだけログインします。

### 開発用のサーバーURL

Koegakiのサーバー(課金用)の送り先は、既定では `Resources/Info.plist` の `KoegakiServerURL` です。ローカルのサーバーに向けるときは、次のように上書きします(`https` か、`localhost` などローカルの `http` だけ有効)。

```sh
defaults write app.koegaki.mac serverURLOverride http://localhost:8787
# 元に戻す
defaults delete app.koegaki.mac serverURLOverride
```

### 清書の effort の比較

履歴の文字起こし(最新から最大20件)を、既定と `effort: low` の2通りで清書し、結果と所要時間を Markdown で出す開発用ツールです。VoiceCore の `FormatPromptBuilder` をそのまま使うため、アプリと同じプロンプトで比べられます。**Anthropic の API の料金がかかります**(最大40回の呼び出し)。

```sh
ANTHROPIC_API_KEY=sk-ant-... swift run compare-effort --limit 5 > compare.md
```

### 構成

- `Sources/VoiceCore`: ドメイン層(Foundation のみ。文体の判定、プロンプト、API 呼び出し、パイプライン、履歴)
- `Sources/VoiceInputApp`: macOS メニューバーアプリ(ホットキー、録音、貼り付け、キーチェーン、UI、Sparkle)
- `Sources/CompareEffort`: 上の比較ツール

## ライセンス

[MIT](LICENSE) © 2026 yocchan-git
