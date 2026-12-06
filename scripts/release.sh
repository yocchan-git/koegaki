#!/usr/bin/env bash
# リリース用の DMG と appcast.xml を作る。GitHub への公開やデプロイは行わない(最後に手順を表示する)。
#
#   KOEGAKI_SERVER_URL=https://... GITHUB_OWNER=<owner> ./scripts/release.sh 0.2.0
#
# 環境変数:
#   KOEGAKI_SERVER_URL  必須。Koegakiのサーバー(課金用)のURL。ビルドした Info.plist の KoegakiServerURL に埋め込む
#   GITHUB_OWNER        必須。GitHub のユーザー名または組織名(https://github.com/$GITHUB_OWNER/koegaki)
#   SITE_DIR            任意。LP のリポジトリ。既定は ../koegaki-site(public/appcast.xml をここにコピーする)
#   BUILD_NUMBER        任意。CFBundleVersion。既定は日時(YYYYMMDDHHMM)。Sparkle は大きいほど新しいと判断する
#
# 前提:
#   - 署名用の自己署名証明書 "Koegaki Signing"(なければ "VoiceInput Local Signing")がある
#     (配布物の署名が変わると、利用者全員のアクセシビリティの許可が外れるため、アドホック署名では作らない)
#   - Sparkle の署名鍵がキーチェーンにある(下記)。このスクリプトは鍵を作らない
set -euo pipefail

cd "$(dirname "$0")/.."

die() { echo "エラー: $*" >&2; exit 1; }

VERSION="${1:-}"
[ -n "$VERSION" ] || die "バージョンを指定してください(例: ./scripts/release.sh 0.2.0)"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z.]+)?$ ]] || die "バージョンの形式が正しくありません: $VERSION(例: 0.2.0)"

# 1. 署名の証明書
IDENTITIES="$(security find-identity -p codesigning 2>/dev/null || true)"
SIGN_IDENTITY=""
for CANDIDATE in "Koegaki Signing" "VoiceInput Local Signing"; do
  if printf '%s\n' "$IDENTITIES" | grep -q "\"$CANDIDATE\""; then
    SIGN_IDENTITY="$CANDIDATE"
    break
  fi
done
if [ -z "$SIGN_IDENTITY" ]; then
  die "署名の証明書 \"Koegaki Signing\"(または \"VoiceInput Local Signing\")が見つかりません。
アドホック署名で配布すると、利用者全員のアクセシビリティの許可が外れるため、作成を止めました。
証明書の作り方は README.md の「自己署名の証明書」を参照してください"
fi
echo "署名: $SIGN_IDENTITY"

# 2. Sparkle の公開鍵(鍵がなければ案内して止める。鍵はここでは作らない)
SPARKLE_BIN=".build/artifacts/sparkle/Sparkle/bin"
if [ ! -x "$SPARKLE_BIN/generate_keys" ] || [ ! -x "$SPARKLE_BIN/generate_appcast" ]; then
  echo "Sparkle のツールが見つかりません。swift build を一度実行してください" >&2
  die "$SPARKLE_BIN/generate_keys がありません"
fi
# 鍵がないときは、エラー文を標準出力に出して終了コード1になる。終了コードと形式(Base64の32バイト=44文字)の両方で確かめる
SU_PUBLIC_ED_KEY=""
if KEY_OUTPUT="$("$SPARKLE_BIN/generate_keys" -p 2>&1)"; then
  KEY_OUTPUT="$(printf '%s' "$KEY_OUTPUT" | tr -d '[:space:]')"
  if [[ "$KEY_OUTPUT" =~ ^[A-Za-z0-9+/]{43}=$ ]]; then SU_PUBLIC_ED_KEY="$KEY_OUTPUT"; fi
fi
if [ -z "$SU_PUBLIC_ED_KEY" ]; then
  die "Sparkle の署名鍵がキーチェーンにありません。
  $PWD/$SPARKLE_BIN/generate_keys を一度実行して鍵を作り、
  $PWD/$SPARKLE_BIN/generate_keys -x <ファイル> でバックアップしてください(ファイルはパスワードマネージャーなどに保管)。
鍵を失くすと、既存の利用者へアップデートを配れなくなります"
fi

# 3. 必須の環境変数
[ -n "${KOEGAKI_SERVER_URL:-}" ] || die "環境変数 KOEGAKI_SERVER_URL が未指定です(例: KOEGAKI_SERVER_URL=https://api.example.com)"
[ -n "${GITHUB_OWNER:-}" ] || die "環境変数 GITHUB_OWNER が未指定です(https://github.com/<OWNER>/koegaki の <OWNER>)"
SITE_DIR="${SITE_DIR:-../koegaki-site}"
[ -d "$SITE_DIR" ] || die "SITE_DIR が見つかりません: $SITE_DIR(LP のリポジトリを指定してください)"
BUILD_NUMBER="${BUILD_NUMBER:-$(date +%Y%m%d%H%M)}"

# バージョンと鍵を埋め込んでビルドし、署名する(元の Resources/Info.plist は書き換わらない)
SIGN_IDENTITY="$SIGN_IDENTITY" \
APP_VERSION="$VERSION" \
APP_BUILD="$BUILD_NUMBER" \
SU_PUBLIC_ED_KEY="$SU_PUBLIC_ED_KEY" \
KOEGAKI_SERVER_URL="$KOEGAKI_SERVER_URL" \
  ./scripts/build.sh release

APP="build/Koegaki.app"
codesign --verify --deep --strict "$APP" || die "署名の検証に失敗しました"

# 4. DMG(Koegaki.app と /Applications へのリンク)
DMG="dist/Koegaki-$VERSION.dmg"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p dist
rm -f "$DMG"
cp -R "$APP" "$STAGE/Koegaki.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Koegaki" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
# LP から常に最新版を直接ダウンロードできるよう、版番号なしの名前の複製も作る
# (releases/latest/download/Koegaki.dmg。appcast の対象と重ならないよう dist/ の外に置く)
LATEST_DMG="build/Koegaki.dmg"
cp "$DMG" "$LATEST_DMG"

# 5. appcast.xml(これまでの項目を引き継ぐため、LP の appcast.xml に項目があれば dist/ に置いてから更新する)
if [ -f "$SITE_DIR/public/appcast.xml" ] && grep -q "<item>" "$SITE_DIR/public/appcast.xml"; then
  cp "$SITE_DIR/public/appcast.xml" dist/appcast.xml
fi
DOWNLOAD_PREFIX="https://github.com/$GITHUB_OWNER/koegaki/releases/download/v$VERSION/"
"$SPARKLE_BIN/generate_appcast" --download-url-prefix "$DOWNLOAD_PREFIX" dist
[ -f dist/appcast.xml ] || die "dist/appcast.xml ができませんでした"
cp dist/appcast.xml "$SITE_DIR/public/appcast.xml"

# 6. 人間がやること(ここでは実行しない)
cat <<DONE

作成しました:
  $DMG
  $SITE_DIR/public/appcast.xml(更新済み)

次は人間が行います。

1. GitHub Release を作り、DMG を2つ(版番号つき・なし)アップロードする
     gh release create "v$VERSION" "$PWD/$DMG" "$PWD/$LATEST_DMG" --repo "$GITHUB_OWNER/koegaki" --title "Koegaki $VERSION" --notes "変更点を書く"
   (appcast の URL: ${DOWNLOAD_PREFIX}Koegaki-$VERSION.dmg と一致します)

2. LP(appcast.xml を含むサイト)をデプロイする
     cd "$SITE_DIR" && npx wrangler pages deploy --branch main

3. 公開後、古いバージョンのアプリで「アップデートを確認…」を押し、更新できることを確認する
DONE
