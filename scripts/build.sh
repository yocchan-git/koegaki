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

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/VoiceInputApp" "$APP/Contents/MacOS/Koegaki"
cp Resources/Info.plist "$APP/Contents/Info.plist"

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

codesign --force --sign "$SIGN_IDENTITY" "$APP"

if [ "$SIGN_IDENTITY" = "-" ]; then
  echo "署名: アドホック(再ビルドのたびにアクセシビリティの許可が外れることがあります)"
else
  echo "署名: $SIGN_IDENTITY"
fi

echo "ビルド完了: $APP"
echo "起動: open $APP"
