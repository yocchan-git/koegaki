#!/usr/bin/env bash
# Koegaki.app をビルドして build/ に置く。
#   ./scripts/build.sh            # release ビルド
#   ./scripts/build.sh debug      # debug ビルド
#   SIGN_IDENTITY="Apple Development: Your Name (XXXXXXXXXX)" ./scripts/build.sh
#
# 署名の選び方(上から順に優先):
#   1. 環境変数 SIGN_IDENTITY が設定されていればそれを使う
#   2. ログインキーチェーンに自己署名のコード署名証明書 "Koegaki Signing"、なければ旧名の "VoiceInput Local Signing" があればそれを使う
#   3. どちらもなければアドホック署名("-")
# アドホック署名だと、再ビルドのたびに署名が変わり、アクセシビリティ権限が外れることがある。
# 証明書の作り方は README.md を参照(キーチェーンアクセスで一度作るだけ。この Mac の中だけで完結する)。
# Xcodeで無料のApple IDを登録して作られる "Apple Development" 証明書を SIGN_IDENTITY で指定してもよい。
#   証明書の一覧: security find-identity -p codesigning
#
# リリース用の環境変数(scripts/release.sh が設定する。普通のビルドでは不要):
#   APP_VERSION           CFBundleShortVersionString(例: 0.2.0)
#   APP_BUILD             CFBundleVersion(ビルド番号)
#   SU_PUBLIC_ED_KEY      Sparkle の公開鍵(SUPublicEDKey)
#   KOEGAKI_SERVER_URL    KoegakiServerURL
# 値は、ビルドした Info.plist にだけ埋め込む(Resources/Info.plist は書き換えない)。埋め込みは署名の前に行う。
set -euo pipefail

cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
APP="build/Koegaki.app"

# Universal binary(arm64 + x86_64)。--arch の複数指定が使えなければ、アーキテクチャごとにビルドして lipo で結合する
BIN_DIR=""
if swift build -c "$CONFIG" --product VoiceInputApp --arch arm64 --arch x86_64; then
  BIN_DIR="$(swift build -c "$CONFIG" --arch arm64 --arch x86_64 --show-bin-path)"
fi
if [ -z "$BIN_DIR" ] || [ ! -f "$BIN_DIR/VoiceInputApp" ]; then
  echo "複数アーキテクチャの一括ビルドに失敗したため、個別にビルドして lipo で結合します"
  mkdir -p build/universal
  for ARCH in arm64 x86_64; do
    swift build -c "$CONFIG" --product VoiceInputApp --arch "$ARCH"
    cp "$(swift build -c "$CONFIG" --arch "$ARCH" --show-bin-path)/VoiceInputApp" "build/universal/VoiceInputApp-$ARCH"
  done
  lipo -create -output build/universal/VoiceInputApp build/universal/VoiceInputApp-arm64 build/universal/VoiceInputApp-x86_64
  BIN_DIR="build/universal"
fi

# 古いバンドルの残りを持ち越さない
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN_DIR/VoiceInputApp" "$APP/Contents/MacOS/Koegaki"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Info.plist への値の埋め込み(署名の前)
PLIST="$APP/Contents/Info.plist"
set_plist() {
  /usr/libexec/PlistBuddy -c "Set :$1 $2" "$PLIST" 2>/dev/null \
    || /usr/libexec/PlistBuddy -c "Add :$1 string $2" "$PLIST"
}
[ -z "${APP_VERSION:-}" ] || set_plist CFBundleShortVersionString "$APP_VERSION"
[ -z "${APP_BUILD:-}" ] || set_plist CFBundleVersion "$APP_BUILD"
[ -z "${SU_PUBLIC_ED_KEY:-}" ] || set_plist SUPublicEDKey "$SU_PUBLIC_ED_KEY"
[ -z "${KOEGAKI_SERVER_URL:-}" ] || set_plist KoegakiServerURL "$KOEGAKI_SERVER_URL"

# Sparkle.framework を同梱する(シンボリックリンクを保つため cp -R)
SPARKLE_FRAMEWORK="$(find .build/artifacts -type d -name Sparkle.framework -path '*macos-arm64_x86_64*' 2>/dev/null | head -n 1)"
if [ -z "$SPARKLE_FRAMEWORK" ]; then
  echo "エラー: Sparkle.framework が見つかりません(swift build で取得されるはずです)" >&2
  exit 1
fi
cp -R "$SPARKLE_FRAMEWORK" "$APP/Contents/Frameworks/Sparkle.framework"

# 実行ファイルが Contents/Frameworks を探せるようにする。すでにある場合はエラーにしない
install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/Koegaki" 2>/dev/null || true

if [ -z "${SIGN_IDENTITY:-}" ]; then
  SIGN_IDENTITY="-"
  IDENTITIES="$(security find-identity -p codesigning 2>/dev/null || true)"
  # 優先順: Koegaki Signing → 旧名の VoiceInput Local Signing
  # -v を付けない: 信頼設定していない自己署名ルートは「有効」扱いにならず -v だと出ないため
  for CANDIDATE in "Koegaki Signing" "VoiceInput Local Signing"; do
    if printf '%s\n' "$IDENTITIES" | grep -q "\"$CANDIDATE\""; then
      SIGN_IDENTITY="$CANDIDATE"
      break
    fi
  done
fi

echo "アーキテクチャ: $(lipo -archs "$APP/Contents/MacOS/Koegaki")"

# Sparkle のドキュメントどおり、内側から外側へ、同じ証明書で署名する:
#   XPCサービス → Autoupdate → Updater.app → framework → アプリ本体
# (--deep は使わない。Hardened Runtime も付けない: 自己署名はチームIDがなく、ライブラリ検証で framework が読めなくなるため)
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
sign() { codesign --force --sign "$SIGN_IDENTITY" "$@"; }
for XPC in "$SPARKLE"/XPCServices/*.xpc; do
  [ -e "$XPC" ] && sign --preserve-metadata=entitlements "$XPC"
done
sign "$SPARKLE/Autoupdate"
sign "$SPARKLE/Updater.app"
sign "$APP/Contents/Frameworks/Sparkle.framework"
sign "$APP"

if [ "$SIGN_IDENTITY" = "-" ]; then
  echo "署名: アドホック(再ビルドのたびにアクセシビリティの許可が外れることがあります)"
else
  echo "署名: $SIGN_IDENTITY"
fi

echo "ビルド完了: $APP"
echo "起動: open $APP"
