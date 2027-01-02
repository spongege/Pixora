#!/usr/bin/env bash
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
archive="${1:?Pass the path to the release ZIP}"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
ditto -x -k "$archive" "$scratch"
app="$scratch/Pixora.app"
plutil -lint "$app/Contents/Info.plist"
python3 "$repo/scripts/verify-collection.py" "$app/Contents/Resources/Collection"
codesign --verify --strict --deep --verbose=2 "$app"
PIXORA_VERIFY_REPAIR=1 make -C "$repo" test-installed-cores CORE_DIR="$app/Contents/Frameworks"

# Ask the window server to close only the copy extracted into this test directory.
cat > "$scratch/quit.swift" <<'SWIFT'
import AppKit
let url = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath()
guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.pixora.handheld.mac").first(where: {
    $0.bundleURL?.resolvingSymlinksInPath().path == url.path
}), app.terminate() else { exit(1) }
SWIFT
xcrun swiftc "$scratch/quit.swift" -o "$scratch/quit"

library="$scratch/library"
fixture="$scratch/Window Test.gb"
python3 - "$fixture" <<'PYTHON'
import pathlib, sys
rom = bytearray(32768)
rom[0x100:0x102] = bytes([0x18, 0xfe])
rom[0x134:0x13e] = b"PIXORATEST"
rom[0x147], rom[0x149] = 3, 2
rom[0x14d] = (-sum(rom[0x134:0x14d]) - 25) & 255
pathlib.Path(sys.argv[1]).write_bytes(rom)
PYTHON
digest="$(shasum -a 256 "$fixture" | cut -d' ' -f1)"
for round in 1 2 3; do
  if [[ "$round" == 1 ]]; then target="$fixture"; else target="pixora://play/$digest"; fi
  open -n -W --env "PIXORA_LIBRARY_ROOT=$library" -a "$app" "$target" &
  opener=$!
  for ((i=0; i<60; ++i)); do
    [[ -s "$library/Library/library.json" ]] && break
    kill -0 "$opener" || exit 1
    sleep 1
  done
  sleep 3
  "$scratch/quit" "$app"
  for ((i=0; i<30; ++i)); do
    if ! kill -0 "$opener" 2>/dev/null; then break; fi
    sleep 1
  done
  if kill -0 "$opener" 2>/dev/null; then echo "Pixora did not finish quitting" >&2; exit 1; fi
  wait "$opener"
  python3 - "$library" "$round" "$digest" <<'PY'
import json, pathlib, sys
root, rounds, digest = pathlib.Path(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
games = json.loads((root / "Library/library.json").read_text())
assert len(games) == 1 and games[0]["sha256"] == digest and games[0]["playTimeSeconds"] > 0
folder = root / "Saves/States" / games[0]["id"]
states = json.loads((folder / "states.json").read_text())
assert len(states) == min(rounds, 2) and states[0]["slot"] == -1, states
if rounds >= 2:
    assert states[1]["slot"] == -2 and states[0]["id"] != states[1]["id"]
if rounds == 3:
    history = root / "Saves/History/gb" / digest
    versions = [json.loads(p.read_text()) for p in history.glob("*/version.json")]
    version = next(item for item in versions if item["kind"] == "state")
    archive = history / version["id"]
    assert (archive / "save").read_bytes().startswith(b"PXST")
    assert (archive / "preview.png").read_bytes().startswith(b"\x89PNG")
for state in states:
    assert state["coreID"] == "pixora.core.gambatte_libretro", state["coreID"]
    assert (folder / state["fileName"]).read_bytes().startswith(b"PXST")
    assert (folder / state["thumbnailFileName"]).read_bytes().startswith(b"\x89PNG")
print(f"Window launch {rounds}: persisted {len(states)} playable checkpoint(s).")
PY
done
