#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

SKIP_CORES=0
for arg in "$@"; do
  [[ "$arg" == "--skip-cores" ]] && SKIP_CORES=1
done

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

if [[ "$SKIP_CORES" -eq 0 ]]; then
  echo "==> Building bundled production emulation cores for iPhone (arm64 .framework bundles)..."
  ./scripts/build-cores.sh --platform ios
fi

echo "==> Packaging $OUT_IPA with all bundled zero-config cores..."
rm -rf "$IPA_STAGE"
mkdir -p "$IPA_STAGE/Payload" "$OUT_DIR"
cp -R "$APP_PATH" "$IPA_STAGE/Payload/"

FW_DST="$IPA_STAGE/Payload/Pixora.app/Frameworks"
mkdir -p "$FW_DST"
if [[ -d "$ROOT_DIR/build/cores/ios" ]]; then
  shopt -s nullglob
  for fw in "$ROOT_DIR/build/cores/ios"/*.framework; do
    echo "    Embedding iOS core framework: $(basename "$fw")"
    rm -rf "$FW_DST/$(basename "$fw")"
    cp -R "$fw" "$FW_DST/"
  done
  shopt -u nullglob
fi

rm -f "$OUT_IPA"
if [[ -d "$ROOT_DIR/build/cores/ios/Notices" ]]; then
  ditto "$ROOT_DIR/build/cores/ios/Notices" "$IPA_STAGE/Payload/Pixora.app/Core Notices"
fi
(cd "$IPA_STAGE" && zip -qr "$OUT_IPA" Payload)

python3 "$ROOT_DIR/scripts/verify-collection.py" "$OUT_IPA"
echo "==> Done: $OUT_IPA"
echo "Bundled core frameworks inside Payload/Pixora.app/Frameworks/:"
ls -lh "$FW_DST" || true
echo "Sideload onto iPhone using a development signing profile (see docs/INSTALL.md)."
