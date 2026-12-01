#!/usr/bin/env bash
# VoiceInput.app をビルドして build/ に置く。
#   ./scripts/build.sh            # release ビルド
#   ./scripts/build.sh debug      # debug ビルド
#   SIGN_IDENTITY="Apple Development: Your Name (XXXXXXXXXX)" ./scripts/build.sh
#
# 署名なし(アドホック署名)だと、再ビルドのたびにアクセシビリティ権限が外れることがある。
# Xcodeで無料のApple IDを登録すると "Apple Development" 証明書が作られるので、それを指定すると権限が維持される。
#   証明書の一覧: security find-identity -v -p codesigning
set -euo pipefail

cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
APP="build/VoiceInput.app"

swift build -c "$CONFIG" --product VoiceInputApp
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/VoiceInputApp" "$APP/Contents/MacOS/VoiceInput"
cp Resources/Info.plist "$APP/Contents/Info.plist"

codesign --force --sign "${SIGN_IDENTITY:--}" "$APP"

echo "ビルド完了: $APP"
echo "起動: open $APP"
