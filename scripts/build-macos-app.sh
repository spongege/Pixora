#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build/macos"
APP_BUNDLE="$BUILD_DIR/Pixora.app"
SKIP_CORES=0

for arg in "$@"; do
  [[ "$arg" == "--skip-cores" ]] && SKIP_CORES=1
done

if [[ "$SKIP_CORES" -eq 0 ]]; then
  echo "==> Building bundled production emulation cores for macOS..."
  "$ROOT_DIR/scripts/build-cores.sh" --platform macos
fi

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

ditto "$ROOT_DIR/Sources/PixoraCore/Resources/Collection" "$APP_BUNDLE/Contents/Resources/Collection"
cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/Pixora"
chmod +x "$APP_BUNDLE/Contents/MacOS/Pixora"

if [[ -d "$ROOT_DIR/build/cores/macos" ]]; then
  shopt -s nullglob
  for dylib in "$ROOT_DIR/build/cores/macos"/*.dylib; do
    echo "    Embedding core: $(basename "$dylib")"
    cp "$dylib" "$APP_BUNDLE/Contents/Frameworks/"
  done
  shopt -u nullglob
fi

# Generate all ten sizes used by Finder and the Dock from the same app artwork.
iconset="$BUILD_DIR/Pixora.iconset"
mkdir -p "$iconset"
icon="$ROOT_DIR/AppResources/Assets.xcassets/AppIcon.appiconset/Pixora.png"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" "$icon" --out "$iconset/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z "$double" "$double" "$icon" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$APP_BUNDLE/Contents/Resources/Pixora.icns"
if [[ -d "$ROOT_DIR/build/cores/macos/Notices" ]]; then
  ditto "$ROOT_DIR/build/cores/macos/Notices" "$APP_BUNDLE/Contents/Resources/Core Notices"
fi

sed \
  -e 's/$(EXECUTABLE_NAME)/Pixora/g' \
  -e 's/$(PRODUCT_BUNDLE_IDENTIFIER)/com.pixora.handheld.mac/g' \
  -e 's/$(MARKETING_VERSION)/0.6.0/g' \
  -e 's/$(CURRENT_PROJECT_VERSION)/6/g' \
  "$ROOT_DIR/AppResources/Info-macOS.plist" > "$APP_BUNDLE/Contents/Info.plist"

if command -v codesign >/dev/null 2>&1; then
  echo "==> Ad-hoc signing bundled cores and Pixora.app..."
  shopt -s nullglob
  for dylib in "$APP_BUNDLE/Contents/Frameworks"/*.dylib; do
    codesign --force --sign - "$dylib"
  done
  shopt -u nullglob
  codesign --force --sign - "$APP_BUNDLE"
  codesign --verify --strict --deep "$APP_BUNDLE"
fi

echo "==> Done: $APP_BUNDLE"
echo "Bundled cores inside Pixora.app/Contents/Frameworks/:"
ls -lh "$APP_BUNDLE/Contents/Frameworks" || true
echo "Run with: open \"$APP_BUNDLE\""
