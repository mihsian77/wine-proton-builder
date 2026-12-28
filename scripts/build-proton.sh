#!/usr/bin/env bash
# ==============================================================================
# build-proton.sh - bionic 线构建（GameNative/proton-wine 基底）
#
# 宿主环境：Linux x86_64（CI runner 或本地）
# 目标环境：Android bionic，x86_64 / arm64ec，SDK 28
#
# 前置依赖（由工作流或本地脚本准备）：
#   $HOME/termuxfs/<arch>/data/data/com.termux/files/usr   bionic 兼容库
#   $HOME/Android/Sdk/ndk/<ver>/toolchains/llvm/prebuilt/linux-x86_64/bin  NDK clang
#   $HOME/toolchains/llvm-mingw-*/bin                      PE 侧 llvm-mingw
#   NTSYNC_ANDROID_DIR                                      ntsync-android 检出
#
# 用法：
#   build-proton.sh --srcdir <proton-wine 源目录> --arch x86_64|aarch64 [--steps all|prepare|build]
# ==============================================================================
set -euo pipefail

SRCDIR=""
ARCH=""
STEPS="all"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

while [ $# -gt 0 ]; do
  case "$1" in
    --srcdir) SRCDIR="$2"; shift 2 ;;
    --arch)   ARCH="$2"; shift 2 ;;
    --steps)  STEPS="$2"; shift 2 ;;
    *) echo "未知参数: $1"; exit 2 ;;
  esac
done

[ -n "$SRCDIR" ] || { echo "ERROR: 必须指定 --srcdir"; exit 2; }
[ -d "$SRCDIR/build-scripts" ] || { echo "ERROR: $SRCDIR 不是 proton-wine 源码目录"; exit 2; }
SRCDIR="$(cd "$SRCDIR" && pwd)"
case "$ARCH" in x86_64) STEP="build-step-x86_64.sh" ;; aarch64) STEP="build-step-arm64ec.sh" ;; *) echo "ERROR: arch 必须是 x86_64 或 aarch64"; exit 2 ;; esac

cd "$SRCDIR"

if [ "$STEPS" = "all" ] || [ "$STEPS" = "prepare" ]; then
  if [ ! -f configure ]; then
    if [ -f build-scripts/build-step0-autogen.sh ]; then
      echo "==> build-step0-autogen.sh"
      bash build-scripts/build-step0-autogen.sh
    else
      echo "==> autogen.sh"
      bash autogen.sh
    fi
  fi
  if [ ! -d wine-tools ]; then
    echo "==> wine-tools（step 0）"
    bash build-scripts/build-step0.sh
  fi
fi

if [ "$ARCH" = "aarch64" ]; then
  echo "==> sysvshm"
  bash "build-scripts/$STEP" --build-sysvshm
fi

echo "==> ntsync-android 用户态库"
bash "build-scripts/$STEP" --build-ntsync-android

# 上游 Proton 构建脚本显式传 --without-gettext，导致 po/zh_CN.mo 不生成、
# 内置 PE 没有中文资源。这里在 configure 前切回 --with-gettext，并在后续步骤校验产物。
STEP_SCRIPT="$SRCDIR/build-scripts/$STEP"
if grep -q -- '--without-gettext' "$STEP_SCRIPT"; then
  sed -i 's/--without-gettext/--with-gettext/g' "$STEP_SCRIPT"
  echo "==> 启用 gettext 编译（替换上游 --without-gettext）"
fi

echo "==> configure"
bash "build-scripts/$STEP" --configure
if [ ! -f "$SRCDIR/Makefile" ] || grep -Eq '^MSGFMT[[:space:]]*=[[:space:]]*false$' "$SRCDIR/Makefile"; then
  echo "ERROR: gettext 未启用（MSGFMT=false），中文翻译不会被编入 PE；请检查宿主是否安装 gettext/msgfmt" >&2
  exit 1
fi

echo "==> patches (proton)"
VER="$(sed -n 's/^Wine version //p' "$SRCDIR/VERSION" 2>/dev/null | head -1 | tr -d '\r')"
[ -n "$VER" ] || VER="11.0"
bash "$ROOT/scripts/apply-patches.sh" \
  --srcdir "$SRCDIR" \
  --patches "$ROOT/patches" \
  --manifest "$ROOT/patches/proton/manifest.tsv" \
  --profile enhanced \
  --version "$VER" \
  --strict \
  --log "$SRCDIR/patch-log-proton.txt"

echo "==> zh_CN 翻译校验"
bash "$ROOT/scripts/check-zh-cn.sh" po "$SRCDIR/po/zh_CN.po"

echo "==> build"
bash "build-scripts/$STEP" --build
if [ ! -s "$SRCDIR/po/zh_CN.mo" ]; then
  echo "ERROR: 构建未生成 po/zh_CN.mo，内置 PE 中文资源不会生效" >&2
  exit 1
fi

echo "==> install"
bash "build-scripts/$STEP" --install

case "$ARCH" in
  x86_64)  OUT_DIR="$HOME/compiled-files-x86_64" ;;
  aarch64) OUT_DIR="$HOME/compiled-files-aarch64" ;;
esac
mapfile -t NOTEPADS < <(find "$OUT_DIR/lib/wine" -path '*-windows/notepad.exe' -type f 2>/dev/null | sort)
if [ "${#NOTEPADS[@]}" -eq 0 ]; then
  echo "ERROR: 未在 $OUT_DIR/lib/wine 找到 *-windows/notepad.exe，无法校验中文资源" >&2
  exit 1
fi
echo "==> zh_CN PE 资源校验"
bash "$ROOT/scripts/check-zh-cn.sh" pe "${NOTEPADS[@]}"

echo "PROTON_BUILD_OK arch=$ARCH"
