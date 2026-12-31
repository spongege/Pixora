#!/usr/bin/env bash
set -euo pipefail

# Builds Pixora's 9 bundled zero-config production emulation cores:
#   - fceumm_libretro            (NES / Famicom)
#   - gambatte_libretro          (Game Boy / Game Boy Color)
#   - vba_next_libretro          (Game Boy Advance - built-in HLE BIOS)
#   - snes9x_libretro            (SNES / Super Famicom)
#   - melonds_libretro           (Nintendo DS - built-in FreeBIOS, Dual-Screen + Touch)
#   - parallel_n64_libretro      (Nintendo 64 - Threaded Angrylion software RDP, JIT-free iOS)
#   - genesis_plus_gx_libretro   (Sega Genesis / Mega Drive, Master System, Game Gear)
#   - pcsx_rearmed_libretro      (PlayStation 1 - built-in HLE BIOS, JIT-free iOS)
#   - mednafen_pce_fast_libretro (PC Engine / TurboGrafx-16)
#
# Usage:
#   ./scripts/build-cores.sh --platform linux|macos|ios [--cores "fceumm gambatte ..."]

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SRC_ROOT="$ROOT_DIR/build/core-sources"
PLATFORM=""
SELECTED_CORES="fceumm gambatte vba_next snes9x melonds parallel_n64 genesis_plus_gx pcsx_rearmed mednafen_pce_fast"
TRANSPORT="auto"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --platform) PLATFORM="$2"; shift 2 ;;
    --cores)    SELECTED_CORES="$2"; shift 2 ;;
    --transport) TRANSPORT="$2"; shift 2 ;;
    *) echo "Unknown argument: $1" >&2; exit 1 ;;
  esac
done

if [[ -z "$PLATFORM" ]]; then
  if [[ "$(uname -s)" == "Darwin" ]]; then
    PLATFORM="macos"
  else
    PLATFORM="linux"
  fi
fi

if [[ "$TRANSPORT" == "auto" ]]; then
  if [[ -n "${GITHUB_ACTIONS:-}" ]]; then
    TRANSPORT="https"
  elif ssh -o BatchMode=yes -o ConnectTimeout=5 -T git@github.com 2>&1 | grep -qi "successfully authenticated"; then
    TRANSPORT="ssh"
  else
    TRANSPORT="https"
  fi
fi

if command -v nproc >/dev/null 2>&1; then
  JOBS="$(nproc)"
elif command -v sysctl >/dev/null 2>&1; then
  JOBS="$(sysctl -n hw.ncpu)"
else
  JOBS=4
fi

OUT_DIR="$ROOT_DIR/build/cores/$PLATFORM"
mkdir -p "$SRC_ROOT" "$OUT_DIR"

repo_url() {
  local slug="$1"
  if [[ "$TRANSPORT" == "ssh" ]]; then
    echo "git@github.com:${slug}.git"
  else
    echo "https://github.com/${slug}.git"
  fi
}

ensure_source() {
  local name="$1"
  local slug="$2"
  local commit="$3"
  local sparse_dirs="${4:-}"
  local dir="$SRC_ROOT/$name"

  if [[ -d "$dir/.git" && "$(git -C "$dir" rev-parse --verify HEAD 2>/dev/null || true)" == "$commit" ]]; then
    return 0
  fi

  local url
  url="$(repo_url "$slug")"
  echo "==> Fetching $name ($slug @ ${commit:0:10})..."
  mkdir -p "$dir"
  if [[ ! -d "$dir/.git" ]]; then
    git -C "$dir" init -q
    git -C "$dir" remote add origin "$url"
  elif [[ -n "$(git -C "$dir" status --porcelain --untracked-files=no)" ]]; then
    echo "Local source changes in $dir; cannot switch revisions." >&2
    return 1
  fi
  if [[ -n "$sparse_dirs" ]]; then
    git -C "$dir" sparse-checkout init --cone
    # shellcheck disable=SC2086
    git -C "$dir" sparse-checkout set $sparse_dirs
    git -C "$dir" fetch --depth 1 --filter=blob:none origin "$commit"
  else
    git -C "$dir" fetch --depth 1 origin "$commit"
  fi
  git -C "$dir" checkout -q --detach "$commit"
}

wrap_ios_framework() {
  local dylib_path="$1"
  local core_name="$2" # e.g. fceumm_libretro
  local fw_dir="$OUT_DIR/${core_name}.framework"
  local bundle_id="com.pixora.core.${core_name//_/.}"

  rm -rf "$fw_dir"
  mkdir -p "$fw_dir"
  cp "$dylib_path" "$fw_dir/$core_name"
  chmod +x "$fw_dir/$core_name"
  install_name_tool -id "@rpath/${core_name}.framework/${core_name}" "$fw_dir/$core_name"

  cat > "$fw_dir/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>${core_name}</string>
    <key>CFBundleIdentifier</key>
    <string>${bundle_id}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${core_name}</string>
    <key>CFBundlePackageType</key>
    <string>FMWK</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>MinimumOSVersion</key>
    <string>17.0</string>
    <key>CFBundleSupportedPlatforms</key>
    <array>
        <string>iPhoneOS</string>
    </array>
</dict>
</plist>
EOF
}

build_one_core() {
  local name="$1"
  local slug=""
  local commit=""
  local subdir="."
  local makefile=""
  local target_base=""
  local sparse_dirs=""
  local extra_make_args=()
  case "$name" in
    fceumm)
      slug="libretro/libretro-fceumm"
      commit="dac51b8e48afffb0532190972b94e4a5aea7d6f1"
      makefile="Makefile.libretro"
      target_base="fceumm_libretro"
      extra_make_args+=("HAVE_HDPACK=0")
      ;;
    gambatte)
      slug="libretro/gambatte-libretro"
      commit="5ab5012179b54dd2f8c142f324d3e714c98cecac"
      makefile="Makefile.libretro"
      target_base="gambatte_libretro"
      ;;
    vba_next)
      slug="libretro/vba-next"
      commit="3bab02be00131526142149e9267e720576ef186b"
      makefile="Makefile.libretro"
      target_base="vba_next_libretro"
      ;;
    snes9x)
      slug="libretro/snes9x"
      commit="af870e0e46e02c64818d02db221040cc06d4aafc"
      subdir="libretro"
      makefile="Makefile"
      target_base="snes9x_libretro"
      ;;
    genesis_plus_gx)
      slug="libretro/Genesis-Plus-GX"
      commit="5d0164bc3f6795c84bc1f0035554743d14604acc"
      makefile="Makefile.libretro"
      target_base="genesis_plus_gx_libretro"
      sparse_dirs="core libretro"
      ;;
    mednafen_pce_fast)
      slug="libretro/beetle-pce-fast-libretro"
      commit="2e08e70fdb558ad865b738d48ffab5b03c4716e7"
      makefile="Makefile"
      target_base="mednafen_pce_fast_libretro"
      ;;
    melonds)
      slug="libretro/melonDS"
      commit="e67278ed388452bce6d41b54180d26065fd65e21"
      makefile="Makefile"
      target_base="melonds_libretro"
      extra_make_args+=("DISABLE_OPENGL=1" "JIT_ARCH=")
      ;;
    parallel_n64)
      slug="libretro/parallel-n64"
      commit="64a8884805d8c0ba783562d35b56636a6ec37ffa"
      makefile="Makefile"
      target_base="parallel_n64_libretro"
      extra_make_args+=("HAVE_OPENGL=0" "HAVE_VKR_METAL=0" "HAVE_PARALLEL=0" "HAVE_THR_AL=1" "HAVE_GLIDE64=0" "HAVE_GLIDEN64=0" "HAVE_GLN64=0" "HAVE_RICE=0" "WITH_DYNAREC=")
      ;;
    pcsx_rearmed)
      slug="libretro/pcsx_rearmed"
      commit="e18c57469424764a191275868fa292da5899cb42"
      makefile="Makefile.libretro"
      target_base="pcsx_rearmed_libretro"
      extra_make_args+=("DYNAREC=0" "HAVE_PHYSICAL_CDROM=0")
      if [[ "$PLATFORM" == linux && "$(gcc -dumpversion | cut -d. -f1)" -lt 9 ]]; then
        extra_make_args+=("BUILTIN_GPU=peops")
      fi
      ;;
    *)
      echo "Unknown core: $name" >&2
      exit 1
      ;;
  esac

  local stamp="$OUT_DIR/.$name.revision"
  local fingerprint="$commit $PLATFORM $(uname -m) $(git hash-object "$ROOT_DIR/scripts/build-cores.sh")"
  local patch_file="$ROOT_DIR/scripts/core-patches/$name.patch"
  if [[ -f "$patch_file" ]]; then fingerprint+=" $(git hash-object "$patch_file")"; fi
  local binary
  case "$PLATFORM" in
    linux) binary="$OUT_DIR/$target_base.so" ;;
    macos) binary="$OUT_DIR/$target_base.dylib" ;;
    ios) binary="$OUT_DIR/$target_base.framework/$target_base" ;;
    *) echo "Unsupported platform: $PLATFORM" >&2; return 1 ;;
  esac
  if [[ -s "$binary" && -f "$stamp" && "$(cat "$stamp")" == "$fingerprint" ]]; then
    echo "==> [cached] $binary"
    return 0
  fi

  ensure_source "$name" "$slug" "$commit" "$sparse_dirs"

  if [[ -f "$patch_file" ]] && ! git -C "$SRC_ROOT/$name" apply --reverse --check "$patch_file" 2>/dev/null; then
    git -C "$SRC_ROOT/$name" apply "$patch_file"
  fi
  local work_dir="$SRC_ROOT/$name/$subdir"
  if [[ "$PLATFORM" != linux && ( "$name" == genesis_plus_gx || "$name" == mednafen_pce_fast ) ]]; then
    # The bundled zlib 1.2.11 otherwise treats modern Darwin as classic Mac OS
    # and replaces the SDK's fdopen declaration with NULL.
    local -x CFLAGS="${CFLAGS:-} -Dfdopen=fdopen"
    local -x CXXFLAGS="${CXXFLAGS:-} -Dfdopen=fdopen"
  fi

  # Older GCC (< 9) lacks _mm512_set_epi8 used by libretro-common's AVX-512 adler path.
  if [[ "$PLATFORM" == "linux" ]] && command -v gcc >/dev/null 2>&1; then
    local gcc_major
    gcc_major="$(gcc -dumpversion | cut -d. -f1)"
    if [[ "$gcc_major" -lt 9 ]]; then
      local deflate_c
      deflate_c="$(find "$SRC_ROOT/$name" -name encoding_deflate.c 2>/dev/null | head -n 1 || true)"
      if [[ -n "$deflate_c" ]] && grep -q 'define RD_ADLER_AVX512 1' "$deflate_c" &&
          ! grep -Fq '#      if defined(__clang__) || __GNUC__ >= 9' "$deflate_c"; then
        sed -i 's/#      define RD_ADLER_AVX512 1/#      if defined(__clang__) || __GNUC__ >= 9\n#      define RD_ADLER_AVX512 1\n#      endif/' "$deflate_c"
      fi
    fi
  fi

  echo "==> Building $target_base for $PLATFORM ($JOBS jobs)..."

  case "$PLATFORM" in
    linux)
      make -C "$work_dir" -f "$makefile" platform=unix ${extra_make_args[@]+"${extra_make_args[@]}"} clean >/dev/null 2>&1 || true
      make -C "$work_dir" -f "$makefile" -j"$JOBS" platform=unix ${extra_make_args[@]+"${extra_make_args[@]}"}
      cp "$work_dir/${target_base}.so" "$OUT_DIR/${target_base}.so"
      ;;
    macos)
      export MACOSX_DEPLOYMENT_TARGET="14.0"
      make -C "$work_dir" -f "$makefile" platform=osx ${extra_make_args[@]+"${extra_make_args[@]}"} clean >/dev/null 2>&1 || true
      make -C "$work_dir" -f "$makefile" -j"$JOBS" platform=osx OSX_LT_MAVERICKS=NO ${extra_make_args[@]+"${extra_make_args[@]}"}
      cp "$work_dir/${target_base}.dylib" "$OUT_DIR/${target_base}.dylib"
      install_name_tool -id "@rpath/${target_base}.dylib" "$OUT_DIR/${target_base}.dylib"
      ;;
    ios)
      local ios_sdk
      ios_sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
      export IPHONEOS_DEPLOYMENT_TARGET="17.0"
      make -C "$work_dir" -f "$makefile" platform=ios-arm64 ARCH=arm64 arch=arm IOSSDK="$ios_sdk" ${extra_make_args[@]+"${extra_make_args[@]}"} clean >/dev/null 2>&1 || true
      make -C "$work_dir" -f "$makefile" -j"$JOBS" platform=ios-arm64 ARCH=arm64 arch=arm IOSSDK="$ios_sdk" ${extra_make_args[@]+"${extra_make_args[@]}"}
      local built_dylib="$work_dir/${target_base}_ios.dylib"
      if [[ ! -f "$built_dylib" ]]; then
        built_dylib="$work_dir/${target_base}.dylib"
      fi
      wrap_ios_framework "$built_dylib" "$target_base"
      ;;
    *)
      echo "Unsupported platform: $PLATFORM (expected linux, macos, or ios)" >&2
      exit 1
      ;;
  esac

  if [[ "$PLATFORM" != linux ]]; then
    python3 "$ROOT_DIR/scripts/collect-core-notices.py" "$SRC_ROOT/$name" "$OUT_DIR/Notices/$name" "$slug" "$commit"
  fi
  echo "$fingerprint" > "$stamp"
  echo "==> Built $target_base -> $OUT_DIR"
}

for core in $SELECTED_CORES; do
  build_one_core "$core"
done

echo "==> All requested Pixora cores built for $PLATFORM in $OUT_DIR:"
ls -lh "$OUT_DIR"
