#!/usr/bin/env bash
# ==============================================================================
# verify-runtime.sh - 抽检 Wine 运行时包产物
#
# 校验 winedmo.so 与随包 FFmpeg 8 共享库：
#   - RUNPATH=$ORIGIN、NEEDED（libavformat.so.62/libavcodec.so.62/libavutil.so.60）
#   - SONAME、PT_LOAD 16KB 对齐（0x4000）
# 可选校验 WinRunner 归档结构（--winrunner <版本>）：
#   - 单一顶层目录 wine-<版本>/，仅含 bin/lib/share，share/wine/wine.inf 存在
#   - bin/wine 为 64 位 ELF，bin/wineserver 与 ntdll.so 已替换为 com.moon.win
#   - 无 com.winlator 残留、无 .DS_Store/._*/prefixPack* 残留
#
# 用法：
#   verify-runtime.sh <解包目录 | .tar.xz | .txz | .tar.zst | .tzst | .whp | .wcp | .wcp.xz | .zip>
#                     [--require-ffmpeg] [--winrunner <版本>]
# ==============================================================================
set -euo pipefail

usage() {
  echo "用法: $0 <目录|tar.xz|tar.zst|whp|wcp|wcp.xz|zip> [--require-ffmpeg] [--winrunner <版本>]" >&2
}

[ $# -ge 1 ] || { usage; exit 2; }
TARGET="$1"; shift
REQUIRE_FFMPEG=0
WINRUNNER_VERSION=""
while [ $# -gt 0 ]; do
  case "$1" in
    --require-ffmpeg) REQUIRE_FFMPEG=1; shift ;;
    --winrunner)
      [ $# -ge 2 ] || { echo "ERROR: --winrunner 缺少版本参数" >&2; exit 2; }
      WINRUNNER_VERSION="$2"; shift 2 ;;
    *) echo "未知参数: $1" >&2; usage; exit 2 ;;
  esac
done

TMP=""
cleanup() { if [ -n "${TMP:-}" ]; then rm -rf "$TMP"; fi; }
trap cleanup EXIT

extract_zstd() {
  local archive="$1" dest="$2"
  if command -v zstd >/dev/null 2>&1; then
    zstd -dc "$archive" | tar -xf - -C "$dest"
  elif command -v unzstd >/dev/null 2>&1; then
    unzstd -c "$archive" | tar -xf - -C "$dest"
  elif python3 -c 'import zstandard' >/dev/null 2>&1; then
    python3 - "$archive" "$dest" <<'PY'
import sys, tarfile
import zstandard as zstd
archive, dest = sys.argv[1], sys.argv[2]
dctx = zstd.ZstdDecompressor()
with open(archive, 'rb') as f, dctx.stream_reader(f) as reader, \
     tarfile.open(fileobj=reader, mode='r|') as tf:
    try:
        tf.extractall(dest, filter='data')
    except TypeError:
        tf.extractall(dest)
PY
  else
    echo "ERROR: 缺少 zstd 与 Python zstandard，无法解包 $archive" >&2
    exit 2
  fi
}

extract_archive() {
  local archive="$1" dest="$2" lower magic
  lower="$(printf '%s' "$archive" | tr '[:upper:]' '[:lower:]')"
  case "$lower" in
    *.zip)
      command -v unzip >/dev/null 2>&1 || { echo "ERROR: 缺少 unzip" >&2; exit 2; }
      unzip -q "$archive" -d "$dest" ;;
    *.tar.xz|*.txz|*.wcp.xz)
      tar -xJf "$archive" -C "$dest" ;;
    *.tar.zst|*.tzst|*.whp|*.wcp)
      extract_zstd "$archive" "$dest" ;;
    *)
      magic="$(od -An -tx1 -N4 "$archive" | tr -d ' \n')"
      case "$magic" in
        504b0304) command -v unzip >/dev/null 2>&1 || { echo "ERROR: 缺少 unzip" >&2; exit 2; }; unzip -q "$archive" -d "$dest" ;;
        fd377a58) tar -xJf "$archive" -C "$dest" ;;
        28b52ffd) extract_zstd "$archive" "$dest" ;;
        *) echo "ERROR: 不支持的归档格式（magic=$magic）: $archive" >&2; exit 2 ;;
      esac ;;
  esac
}

if [ -d "$TARGET" ]; then
  ROOT="$TARGET"
elif [ -f "$TARGET" ]; then
  TMP="$(mktemp -d)"
  extract_archive "$TARGET" "$TMP"
  ROOT="$TMP"
else
  echo "ERROR: 文件不存在: $TARGET" >&2
  exit 2
fi

mapfile -t WINEDMOS < <(find "$ROOT" -path '*/lib/wine/*-unix/winedmo.so' -type f | sort)
if [ "${#WINEDMOS[@]}" -eq 0 ]; then
  echo "ERROR: 未找到 lib/wine/*-unix/winedmo.so" >&2
  exit 1
fi

check_16k_load() {
  local f="$1" bad
  bad="$(readelf -lW "$f" | awk '$1=="LOAD" && $NF!="0x4000"{print $NF}')"
  [ -z "$bad" ] || { echo "ERROR: $f PT_LOAD 对齐异常（期望 0x4000）: $bad" >&2; exit 1; }
}

for winedmo in "${WINEDMOS[@]}"; do
  unixdir="$(dirname "$winedmo")"
  echo "==> 检查 $winedmo"
  check_16k_load "$winedmo"
  runpath="$(readelf -d "$winedmo" | awk '/RUNPATH|RPATH/{print $NF}')"

  need_ffmpeg=0
  for needed in libavcodec.so.62 libavformat.so.62 libavutil.so.60; do
    if readelf -d "$winedmo" | grep -q "NEEDED.*${needed}"; then
      need_ffmpeg=1
    fi
  done
  if [ "$REQUIRE_FFMPEG" = 1 ] && [ "$need_ffmpeg" = 0 ]; then
    echo "ERROR: $winedmo 未动态链接 FFmpeg 8 库（期望 libavcodec.so.62/libavformat.so.62/libavutil.so.60）" >&2
    exit 1
  fi
  if [ "$need_ffmpeg" = 1 ] || [ "$REQUIRE_FFMPEG" = 1 ]; then
    [ "$runpath" = '[$ORIGIN]' ] || { echo "ERROR: $winedmo RUNPATH=${runpath:-<空>}" >&2; exit 1; }
    for lib in libavcodec.so.62 libavformat.so.62 libavutil.so.60; do
      [ -e "$unixdir/$lib" ] || { echo "ERROR: 缺少随包库 $unixdir/$lib" >&2; exit 1; }
      lib_real="$(readlink -f "$unixdir/$lib")"
      [ -f "$lib_real" ] || { echo "ERROR: 符号链接无效 $unixdir/$lib" >&2; exit 1; }
      soname="$(readelf -d "$lib_real" | awk '/SONAME/{gsub(/[\[\]]/,"",$NF); print $NF}')"
      [ "$soname" = "$lib" ] || { echo "ERROR: $lib_real SONAME=${soname:-<空>}（期望 $lib）" >&2; exit 1; }
      runpath_lib="$(readelf -d "$lib_real" | awk '/RUNPATH|RPATH/{print $NF}')"
      [ "$runpath_lib" = '[$ORIGIN]' ] || { echo "ERROR: $lib_real RUNPATH=${runpath_lib:-<空>}" >&2; exit 1; }
      check_16k_load "$lib_real"
    done
    for needed in libavcodec.so.62 libavformat.so.62 libavutil.so.60; do
      readelf -d "$winedmo" | grep -q "NEEDED.*${needed}" || { echo "ERROR: $winedmo 未动态链接 ${needed}" >&2; exit 1; }
    done
  else
    if [ -n "$runpath" ] && [ "$runpath" != '[$ORIGIN]' ]; then
      echo "ERROR: $winedmo RUNPATH=${runpath}（无 FFmpeg 时仅允许空或 \$ORIGIN）" >&2; exit 1
    fi
    echo "  跳过 FFmpeg 运行库检查（当前 winedmo 未链接 FFmpeg 8）"
  fi
done

if [ -n "$WINRUNNER_VERSION" ]; then
  EXPECT_TOP="wine-${WINRUNNER_VERSION}"
  mapfile -t TOP < <(find "$ROOT" -mindepth 1 -maxdepth 1 -printf '%f\n' | sort)
  if [ "${#TOP[@]}" -eq 1 ] && [ "${TOP[0]}" = "$EXPECT_TOP" ] && [ -d "$ROOT/$EXPECT_TOP" ]; then
    WIN_ROOT="$ROOT/$EXPECT_TOP"
  elif [ "$(basename "$ROOT")" = "$EXPECT_TOP" ] && [ -d "$ROOT/bin" ] && [ -d "$ROOT/lib" ]; then
    WIN_ROOT="$ROOT"
  else
    echo "ERROR: 期望单一顶层目录 ${EXPECT_TOP}/，实际: ${TOP[*]:-<空>}" >&2
    exit 1
  fi

  mapfile -t WIN_ENTRIES < <(find "$WIN_ROOT" -mindepth 1 -maxdepth 1 -printf '%f\n' | sort)
  for entry in "${WIN_ENTRIES[@]}"; do
    case "$entry" in
      bin|lib|share) ;;
      *) echo "ERROR: WinRunner 归档顶层存在多余条目: $entry" >&2; exit 1 ;;
    esac
  done
  [ -d "$WIN_ROOT/bin" ] || { echo "ERROR: 缺少 bin/" >&2; exit 1; }
  [ -d "$WIN_ROOT/lib" ] || { echo "ERROR: 缺少 lib/" >&2; exit 1; }
  [ -f "$WIN_ROOT/share/wine/wine.inf" ] || { echo "ERROR: 缺少 share/wine/wine.inf" >&2; exit 1; }
  [ -x "$WIN_ROOT/bin/wine" ] || { echo "ERROR: bin/wine 不可执行" >&2; exit 1; }
  readelf -h "$WIN_ROOT/bin/wine" | grep -q 'Class:.*ELF64' || { echo "ERROR: bin/wine 不是 64 位 ELF" >&2; exit 1; }

  BAD_META="$(find "$WIN_ROOT" \( -name '.DS_Store' -o -name '._*' -o -iname 'prefixPack*' \) -print -quit)"
  [ -z "$BAD_META" ] || { echo "ERROR: 存在元数据/prefixPack 残留: $BAD_META" >&2; exit 1; }

  OLD_HITS="$(grep -rla 'com.winlator' "$WIN_ROOT" 2>/dev/null || true)"
  [ -z "$OLD_HITS" ] || { echo "ERROR: 仍存在 com.winlator 残留: $(printf '%s' "$OLD_HITS" | head -5)" >&2; exit 1; }

  for req in bin/wineserver lib/wine/x86_64-unix/ntdll.so; do
    [ -f "$WIN_ROOT/$req" ] || { echo "ERROR: 缺少 $req" >&2; exit 1; }
    grep -qa 'com.moon.win' "$WIN_ROOT/$req" || { echo "ERROR: $req 未替换为 com.moon.win" >&2; exit 1; }
  done
  MOON_FILES="$(grep -rla 'com.moon.win' "$WIN_ROOT" 2>/dev/null | wc -l | tr -d ' ')"
  MOON_OCCURRENCES="$(grep -roa 'com.moon.win' "$WIN_ROOT" 2>/dev/null | wc -l | tr -d ' ')"
  [ "$MOON_FILES" -gt 0 ] && [ "$MOON_OCCURRENCES" -gt 0 ] || { echo "ERROR: 未找到 com.moon.win 路径替换" >&2; exit 1; }
  echo "WINRUNNER_VERIFY_OK top=${EXPECT_TOP} moon_files=${MOON_FILES} moon_occurrences=${MOON_OCCURRENCES}"
fi

echo "RUNTIME_VERIFY_OK files=${#WINEDMOS[@]}"
