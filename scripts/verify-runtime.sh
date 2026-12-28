#!/usr/bin/env bash
# ==============================================================================
# verify-runtime.sh - 抽检 Wine 运行时包产物
#
# 校验 winedmo.so 与随包 FFmpeg 8 共享库：
#   - RUNPATH=$ORIGIN、NEEDED（libavformat.so.62/libavcodec.so.62/libavutil.so.60）
#   - SONAME、PT_LOAD 16KB 对齐（0x4000）
#
# 用法：
#   verify-runtime.sh <解包目录 | .whp | .wcp | .zip> [--require-ffmpeg]
# ==============================================================================
set -euo pipefail

[ $# -ge 1 ] || { echo "用法: $0 <目录|whp|wcp|zip> [--require-ffmpeg]" >&2; exit 2; }
TARGET="$1"; shift
REQUIRE_FFMPEG=0
for arg in "$@"; do
  case "$arg" in
    --require-ffmpeg) REQUIRE_FFMPEG=1 ;;
    *) echo "未知参数: $arg" >&2; exit 2 ;;
  esac
done

TMP=""
cleanup() { if [ -n "${TMP:-}" ]; then rm -rf "$TMP"; fi; }
trap cleanup EXIT

if [ -d "$TARGET" ]; then
  ROOT="$TARGET"
elif [ -f "$TARGET" ]; then
  command -v unzip >/dev/null 2>&1 || { echo "ERROR: 缺少 unzip" >&2; exit 2; }
  TMP="$(mktemp -d)"
  unzip -q "$TARGET" -d "$TMP"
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
  [ "$runpath" = '[$ORIGIN]' ] || { echo "ERROR: $winedmo RUNPATH=${runpath:-<空>}" >&2; exit 1; }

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
    echo "  跳过 FFmpeg 运行库检查（当前 winedmo 未链接 FFmpeg 8）"
  fi
done

echo "RUNTIME_VERIFY_OK files=${#WINEDMOS[@]}"
