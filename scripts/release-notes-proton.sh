#!/usr/bin/env bash
# ==============================================================================
# release-notes-proton.sh - bionic Proton 线 Release 正文
#
# 用法：release-notes-proton.sh <版本> <源码 commit> <构建时间 UTC> <arch 列表> [ref] [source_repo]
# ==============================================================================
set -euo pipefail

VER="${1:?缺少版本}"
COMMIT="${2:?缺少源码 commit}"
BUILT_AT="${3:?缺少构建时间}"
ARCHS="${4:?缺少架构列表}"
REF="${5:-proton_${VER}}"
REPO="${6:-GameNative/proton-wine}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

echo "## Proton ${VER}（bionic）"
echo
echo "### 构建信息"
echo
echo "- 版本：\`proton_${VER}\`"
echo "- 架构：${ARCHS//,/ + }（PE 侧 llvm-mingw 20250920）"
echo "- 目标环境：moonlator（mihsian77/moonlator，Android bionic，x86_64 走 Box64、arm64ec 走 FEXCore），SDK 28，16KB 页对齐"
echo "- 上游提交：[\`${COMMIT:0:10}\`](https://github.com/${REPO}/commit/${COMMIT})（${REPO}，ref \`${REF}\`）"
echo "- 构建时间：${BUILT_AT}"
echo
echo "### 构建特性"
echo
echo "- ✅ 用户态 ntsync（ntsync-android v0.2.0，内核 /dev/ntsync 优先、无则自动回退）"
echo "- ✅ fsync / esync（Valve Proton 补丁集）"
echo "- ✅ ARM64EC + x86_64 双架构（arm64ec 变体含 xtajit64 与 aarch64 unix 库）"
echo "- ✅ 16KB 页对齐（Android 15+ 兼容）"
if [ -f "${ROOT}/patches/proton/manifest.tsv" ]; then
  echo "- ✅ 自有补丁层：\`patches/proton/manifest.tsv\`（在 configure 阶段上游 Android/GE 补丁之后严格应用；中文翻译修正随补丁层编入，明细以构建产物 \`patch-log-proton-<arch>.txt\` 为准）"
fi
echo "- ✅ gstreamer / vulkan / pulse / alsa 音视频链路"
echo "- ⚠️ winedmo 已编入，动态依赖 FFmpeg 8.x ABI（libavcodec.so.62 / libavformat.so.62 / libavutil.so.60）：容器内没有这组 soname 时该组件不加载，视频解码走 winegstreamer，其余功能不受影响"
echo
echo "### 文件信息"
echo
for a in ${ARCHS//,/ }; do
  echo "- \`proton-${VER}-${a}.wcp\` — WCP（profile type=Proton，zstd 外层，moonlator 可导入）"
  echo "- \`proton-wine-${VER}-${a}.wcp.xz\` — WCP（profile type=Wine，xz 外层，moonlator 可导入）"
done
echo "- \`SHA256SUMS.txt\` — 校验和"
echo
echo "### 安装"
echo
echo "- moonlator（mihsian77/moonlator）：设置中的 Contents / 本地导入安装 \`proton-${VER}-<arch>.wcp\` 或 \`proton-wine-${VER}-<arch>.wcp.xz\`"
echo "- arm64ec 变体给支持 FEXCore 的设备/容器，x86_64 变体走 Box64"
echo
echo "前缀取自上游 prefixPack，已统一简体中文代码页/区域与 WenQuanYi Micro Hei 字体替换，导入即用。"
