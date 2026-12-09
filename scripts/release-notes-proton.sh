#!/usr/bin/env bash
# ==============================================================================
# release-notes-proton.sh - bionic Proton 线 Release 正文
#
# 用法：release-notes-proton.sh <版本> <源码 commit> <构建时间 UTC> <arch 列表> [ref]
# ==============================================================================
set -euo pipefail

VER="${1:?缺少版本}"
COMMIT="${2:?缺少源码 commit}"
BUILT_AT="${3:?缺少构建时间}"
ARCHS="${4:?缺少架构列表}"
REF="${5:-proton_${VER}}"

echo "## Proton ${VER}（bionic）"
echo
echo "### 构建信息"
echo
echo "- 版本：\`proton_${VER}\`"
echo "- 架构：${ARCHS//,/ + }（PE 侧 llvm-mingw 20250920）"
echo "- 目标环境：Android bionic，SDK 28，16KB 页对齐"
echo "- 上游提交：[\`${COMMIT:0:10}\`](https://github.com/GameNative/proton-wine/commit/${COMMIT})（GameNative/proton-wine，ref \`${REF}\`）"
echo "- 构建时间：${BUILT_AT}"
echo
echo "### 构建特性"
echo
echo "- ✅ 用户态 ntsync（ntsync-android v0.2.0，内核 /dev/ntsync 优先、无则自动回退）"
echo "- ✅ fsync / esync（Valve Proton 补丁集）"
echo "- ✅ ARM64EC + x86_64 双架构（arm64ec 变体含 xtajit64 与 aarch64 unix 库）"
echo "- ✅ 16KB 页对齐（Android 15+ 兼容）"
echo "- ✅ gstreamer / vulkan / pulse / alsa 音视频链路"
echo "- ⚠️ winedmo 已编入，动态依赖 FFmpeg 8.x ABI（libavcodec.so.62 / libavformat.so.62 / libavutil.so.60）：容器内没有这组 soname 时该组件不加载，视频解码走 winegstreamer，其余功能不受影响"
echo
echo "### 文件信息"
echo
for a in ${ARCHS//,/ }; do
  echo "- \`proton-${VER}-${a}.wcp\` — GameNative 系容器（profile type=Proton，zstd 外层）"
  echo "- \`proton-wine-${VER}-${a}.wcp.xz\` — CMOD / Ludashi 系容器（profile type=Wine，xz 外层）"
done
echo "- \`SHA256SUMS.txt\` — 校验和"
echo
echo "### 安装"
echo
echo "- GameNative 容器：导入 \`proton-${VER}-<arch>.wcp\`"
echo "- CMOD / Ludashi 系：导入 \`proton-wine-${VER}-<arch>.wcp.xz\`"
echo "- arm64ec 变体给无 FEX/box64 的容器用；有 FEX 的容器两种都可"
echo
echo "前缀取自上游 prefixPack，已带禁用更新标记，导入即用。"
