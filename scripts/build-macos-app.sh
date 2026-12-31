#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build/macos"
APP_BUNDLE="$BUILD_DIR/Pixora.app"

echo "==> Building Pixora (macOS Release) via SwiftPM..."
swift build -c release --package-path "$ROOT_DIR"

BIN_PATH="$(swift build -c release --show-bin-path --package-path "$ROOT_DIR")/Pixora"
if [[ ! -f "$BIN_PATH" ]]; then
  echo "Error: compiled binary not found at $BIN_PATH" >&2
  exit 1
fi

echo "==> Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources" "$APP_BUNDLE/Contents/Frameworks"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/Pixora"
chmod +x "$APP_BUNDLE/Contents/MacOS/Pixora"

sed \
  -e 's/$(EXECUTABLE_NAME)/Pixora/g' \
  -e 's/$(PRODUCT_BUNDLE_IDENTIFIER)/com.pixora.handheld.mac/g' \
  -e 's/$(MARKETING_VERSION)/0.1.0/g' \
  -e 's/$(CURRENT_PROJECT_VERSION)/1/g' \
  "$ROOT_DIR/AppResources/Info-macOS.plist" > "$APP_BUNDLE/Contents/Info.plist"

if command -v codesign >/dev/null 2>&1; then
  echo "==> Ad-hoc signing Pixora.app..."
  codesign --force --deep --sign - --entitlements "$ROOT_DIR/AppResources/Pixora.entitlements" "$APP_BUNDLE"
fi

echo "==> Done: $APP_BUNDLE"
echo "Run with: open \"$APP_BUNDLE\""
