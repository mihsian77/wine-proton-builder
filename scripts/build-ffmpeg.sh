#!/usr/bin/env bash
# ==============================================================================
# build-ffmpeg.sh - 为 decode 档构建 Wine winedmo 所需的 FFmpeg 8 共享库
#
# 目标环境：Android glibc rootfs（WinRunner / 旧 WinlatorCN；与 Wine 包同目录分发，靠 $ORIGIN 解析）
# 产物：<prefix>/include + <prefix>/lib/libavutil.so.60 / libavformat.so.62 /
#       libavcodec.so.62（含 SONAME 链接）
#
# 用法：build-ffmpeg.sh --prefix <安装目录> [--jobs N]
# ==============================================================================
set -euo pipefail

FFMPEG_VERSION="8.1.1"
FFMPEG_SHA256="b6863adde98898f42602017462871b5f6333e65aec803fdd7a6308639c52edf3"
FFMPEG_URL="https://ffmpeg.org/releases/ffmpeg-${FFMPEG_VERSION}.tar.xz"

PREFIX=""
JOBS="$(nproc)"

command -v patchelf >/dev/null 2>&1 || { echo "ERROR: 缺少 patchelf"; exit 2; }

while [ $# -gt 0 ]; do
  case "$1" in
    --prefix) PREFIX="$2"; shift 2 ;;
    --jobs)   JOBS="$2"; shift 2 ;;
    *) echo "未知参数: $1"; exit 2 ;;
  esac
done

[ -n "${PREFIX}" ] || { echo "ERROR: 必须指定 --prefix"; exit 2; }
mkdir -p "${PREFIX}"
PREFIX="$(cd "${PREFIX}" && pwd)"

check_libs() {
  for lib in libavutil.so.60 libavformat.so.62 libavcodec.so.62; do
    [ -e "${PREFIX}/lib/${lib}" ] || return 1
  done
  [ -f "${PREFIX}/include/libavutil/avutil.h" ] || return 1
  return 0
}

if check_libs; then
  echo "FFMPEG_CACHED prefix=${PREFIX} version=${FFMPEG_VERSION}"
  exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

echo "==> [ffmpeg] 下载 ffmpeg-${FFMPEG_VERSION}.tar.xz"
curl -fL --retry 5 --retry-delay 3 -o "${WORK}/ffmpeg.tar.xz" "${FFMPEG_URL}"
echo "${FFMPEG_SHA256}  ${WORK}/ffmpeg.tar.xz" | sha256sum -c -
tar -xJf "${WORK}/ffmpeg.tar.xz" -C "${WORK}"
cd "${WORK}/ffmpeg-${FFMPEG_VERSION}"

X86ASM_OPT="--disable-x86asm"
if command -v nasm >/dev/null 2>&1; then
  X86ASM_OPT=""
fi

echo "==> [ffmpeg] configure（共享库，16KB 页对齐，x86asm=${X86ASM_OPT:-enabled}）"
# 不在这里写 $ORIGIN：FFmpeg 的 $(call LINK) 会二次展开美元符号；安装后统一 patchelf。
export LDFLAGS="${LDFLAGS:-} -Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384"
./configure \
  --prefix="${PREFIX}" \
  --enable-shared --disable-static \
  --disable-programs --disable-doc --disable-debug \
  --disable-avdevice --disable-avfilter --disable-swscale --disable-swresample \
  --disable-autodetect ${X86ASM_OPT}

echo "==> [ffmpeg] make -j${JOBS}"
make -j"${JOBS}"
make install

echo "==> [ffmpeg] 设置 RUNPATH=\$ORIGIN（16KB page size）"
while IFS= read -r -d '' lib; do
  patchelf --page-size 16384 --set-rpath '$ORIGIN' "${lib}"
done < <(find "${PREFIX}/lib" -maxdepth 1 -type f -name 'libav*.so.*' -print0)

check_libs || { echo "ERROR: FFmpeg 8 产物不完整"; exit 1; }
for lib in libavutil.so.60 libavformat.so.62 libavcodec.so.62; do
  runpath="$(readelf -d "${PREFIX}/lib/${lib}" | awk '/RUNPATH|RPATH/{print $NF}')"
  [ "${runpath}" = '[$ORIGIN]' ] || { echo "ERROR: ${lib} RUNPATH=${runpath}"; exit 1; }
done
echo "FFMPEG_BUILD_OK prefix=${PREFIX} version=${FFMPEG_VERSION}"