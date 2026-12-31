#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "xcodegen is not installed. Install with: brew install xcodegen" >&2
  exit 1
fi

xcodegen generate --spec project.yml
echo "==> Generated Pixora.xcodeproj (targets: Pixora-macOS, Pixora-iOS)"
