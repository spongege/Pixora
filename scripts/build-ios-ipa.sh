#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

if [[ ! -d "Pixora.xcodeproj" ]]; then
  echo "==> Generating Pixora.xcodeproj via XcodeGen..."
  ./scripts/generate-xcode-project.sh
fi

DERIVED_DIR="$ROOT_DIR/build/ios-derived"
IPA_STAGE="$ROOT_DIR/build/ipa"
OUT_DIR="$ROOT_DIR/build/artifacts"
OUT_IPA="$OUT_DIR/Pixora-iOS-unsigned.ipa"

echo "==> Building unsigned Pixora-iOS (Release, iphoneos)..."
xcodebuild \
  -project Pixora.xcodeproj \
  -scheme Pixora-iOS \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath "$DERIVED_DIR" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build

APP_PATH="$DERIVED_DIR/Build/Products/Release-iphoneos/Pixora.app"
if [[ ! -d "$APP_PATH" ]]; then
  echo "Error: built Pixora.app not found at $APP_PATH" >&2
  exit 1
fi

echo "==> Packaging $OUT_IPA..."
rm -rf "$IPA_STAGE"
mkdir -p "$IPA_STAGE/Payload" "$OUT_DIR"
cp -R "$APP_PATH" "$IPA_STAGE/Payload/"
(cd "$IPA_STAGE" && zip -qr "$OUT_IPA" Payload)

echo "==> Done: $OUT_IPA"
echo "Sideload onto iPhone using AltStore, SideStore, Sideloadly, or TrollStore (see docs/INSTALL.md)."
