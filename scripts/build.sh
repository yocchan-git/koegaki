#!/usr/bin/env bash
# VoiceInput.app をビルドして build/ に置く。
#   ./scripts/build.sh            # release ビルド
#   ./scripts/build.sh debug      # debug ビルド
#   SIGN_IDENTITY="Apple Development: Your Name (XXXXXXXXXX)" ./scripts/build.sh
#
# 署名の選び方(上から順に優先):
#   1. 環境変数 SIGN_IDENTITY が設定されていればそれを使う
#   2. ログインキーチェーンに自己署名のコード署名証明書 "VoiceInput Local Signing" があればそれを使う
#   3. どちらもなければアドホック署名("-")
# アドホック署名だと、再ビルドのたびに署名が変わり、アクセシビリティ権限が外れることがある。
# 証明書の作り方は README.md を参照(キーチェーンアクセスで一度作るだけ。この Mac の中だけで完結する)。
# Xcodeで無料のApple IDを登録して作られる "Apple Development" 証明書を SIGN_IDENTITY で指定してもよい。
#   証明書の一覧: security find-identity -p codesigning
set -euo pipefail

cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
APP="build/VoiceInput.app"

swift build -c "$CONFIG" --product VoiceInputApp
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/VoiceInputApp" "$APP/Contents/MacOS/VoiceInput"
cp Resources/Info.plist "$APP/Contents/Info.plist"

LOCAL_IDENTITY="VoiceInput Local Signing"
if [ -z "${SIGN_IDENTITY:-}" ]; then
  # -v を付けない: 信頼設定していない自己署名ルートは「有効」扱いにならず -v だと出ないため
  if security find-identity -p codesigning 2>/dev/null | grep -q "\"$LOCAL_IDENTITY\""; then
    SIGN_IDENTITY="$LOCAL_IDENTITY"
  else
    SIGN_IDENTITY="-"
  fi
fi

codesign --force --sign "$SIGN_IDENTITY" "$APP"

if [ "$SIGN_IDENTITY" = "-" ]; then
  echo "署名: アドホック(再ビルドのたびにアクセシビリティの許可が外れることがあります)"
else
  echo "署名: $SIGN_IDENTITY"
fi

echo "ビルド完了: $APP"
echo "起動: open $APP"
