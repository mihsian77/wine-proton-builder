#!/usr/bin/env bash
# ==============================================================================
# release-notes.sh - 生成 Wine Release 正文
#
# 素材来源：
#   - 上游公告：gitlab.winehq.org/wine/wine 的 ANNOUNCE.md（按 tag 取）
#   - 上游提交信息：构建树 src/（git log -1）
#   - 本仓库补丁清单：patches/ 目录实况
#
# 用法：release-notes.sh <版本> <profile> <格式列表，如 "txz"> [构建树路径] [patch-log]
# ==============================================================================
set -euo pipefail

VER="${1:?用法: release-notes.sh <版本> <profile> <格式列表> [构建树]}"
PROFILE="${2:?缺少 profile}"
FORMATS="${3:?缺少格式列表}"
SRCDIR="${4:-src}"
PATCH_LOG="${5:-patch-log.txt}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

ARCH="x86_64"
ANNOUNCE_URL="https://gitlab.winehq.org/wine/wine/-/raw/wine-${VER}/ANNOUNCE.md"
TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT

# 上游提交信息（构建树里按 tag 拉的浅检出）
SRC_SHA="$(git -C "$SRCDIR" rev-parse HEAD 2>/dev/null || echo unknown)"
SRC_SHORT="${SRC_SHA:0:10}"
SRC_DATE="$(git -C "$SRCDIR" log -1 --format=%cs 2>/dev/null || echo unknown)"
SRC_AUTHOR="$(git -C "$SRCDIR" log -1 --format=%an 2>/dev/null || echo unknown)"
BUILT_AT="$(date -u +%Y-%m-%d\ %H:%M\ UTC)"

# 提交链接优先按 sources.tsv 映射到实际来源仓
SRC_COMMIT_URL="https://github.com/wine-mirror/wine/commit/${SRC_SHA}"
SOURCE_NAME="wine-mirror/wine"
if [ -f "${REPO_ROOT}/sources.tsv" ]; then
  while IFS=$'\t' read -r v repo sha note; do
    case "${v}" in ''|'#'*) continue ;; esac
    if [ "${v}" = "${VER}" ] && [ -n "${repo}" ]; then
      repo="${repo%.git}"
      SRC_COMMIT_URL="${repo}/commit/${SRC_SHA}"
      SOURCE_NAME="${repo}"
      break
    fi
  done < "${REPO_ROOT}/sources.tsv"
fi

echo "## Wine ${VER}（${PROFILE}，${ARCH}）"
echo
echo "### 构建信息"
echo
echo "- 版本：\`wine-${VER}\`"
echo "- 架构：PE i386 + x86_64（WOW64），unix 库 x86_64"
echo "- 目标环境：WinRunner（mihsian77/WinRunner，Android glibc rootfs，应用 ID com.moon.win，x86_64 经 Box64 运行）"
echo "- 上游提交：[\`${SRC_SHORT}\`](${SRC_COMMIT_URL})（${SRC_DATE}，${SRC_AUTHOR}，来源 ${SOURCE_NAME}）"
echo "- 构建时间：${BUILT_AT}"
echo
echo "### 上游本次更新（摘自 ANNOUNCE）"
echo
if curl -sL --max-time 30 "${ANNOUNCE_URL}" -o "$TMP" && grep -q "What's new" "$TMP"; then
  awk '/What.s new in this release/{f=1;next} /^$/{if(f)exit} f' "$TMP" | sed 's/^/  /'
else
  echo "  （上游公告拉取失败，请看 winehq 发布页）"
fi
echo
echo "### 构建特性"
echo
if [ "$PROFILE" = "core" ]; then
  echo "- ✅ 路径修正补丁（socket 目录、NLS、z 盘映射）"
else
  echo "- ✅ 路径修正补丁（socket 目录、NLS、z 盘映射）"
  echo "- ✅ 增强补丁集（清单见 docs/patches.md 与 \`patch-log.txt\`）"
fi
if [ "$PROFILE" = "compat" ]; then
  echo "- ✅ 兼容实验档补丁（legacy i386 字体钩子等，见 \`patch-log.txt\`）"
fi
if [ "$PROFILE" = "decode" ]; then
  echo "- ✅ 解码扩展档：winedmo 启用 FFmpeg 8.1.1（--with-ffmpeg），包内自带 libavutil/libavformat/libavcodec 共享库（RUNPATH=\$ORIGIN）"
fi
echo "- ✅ WOW64（32/64 位 PE 同包）"
echo "- ✅ NLS 汉化随 PE 资源编入"
echo "- ✅ unix 库 16KB 页对齐（Android 15+ 设备兼容）"
echo "- ✅ gstreamer / vulkan / pulse / gnutls 解码与音视频链路"
if [ -f "${PATCH_LOG}" ]; then
  APPLIED=$(awk -F'|' '$1=="APPLIED"{n++} END{print n+0}' "${PATCH_LOG}")
  SKIPPED=$(awk -F'|' '$1=="SKIPPED"{n++} END{print n+0}' "${PATCH_LOG}")
  ALREADY=$(awk -F'|' '$1=="ALREADY"{n++} END{print n+0}' "${PATCH_LOG}")
  ADJUSTED=$(awk -F'|' '$1=="ADJUSTED"{n++} END{print n+0}' "${PATCH_LOG}")
  SKIPPED_VM=$(awk -F'|' '$1=="SKIPPED" && $4=="version_mismatch"{n++} END{print n+0}' "${PATCH_LOG}")
  SKIPPED_OTHER=$(awk -F'|' '$1=="SKIPPED" && $4!="version_mismatch"{n++} END{print n+0}' "${PATCH_LOG}")
  echo "- 补丁执行：applied ${APPLIED} / skipped ${SKIPPED}（其中版本区间外 ${SKIPPED_VM}）/ already ${ALREADY} / adjusted ${ADJUSTED}（明细见 \`patch-log.txt\`）"
  if [ "${SKIPPED_OTHER}" -gt 0 ]; then
    awk -F'|' '$1=="SKIPPED" && $4!="version_mismatch"{printf "- 跳过：%s（%s）\n", $2, ($4==""?"未满足条件":$4)}' "${PATCH_LOG}"
  fi
else
  echo "- 补丁执行明细未找到（缺少 \`patch-log.txt\`）"
fi
echo "- ❌ esync / fsync（上游 ntsync 已覆盖，不再收）"
echo "- ❌ win16（上游已移除）"
echo
echo "### 文件信息"
echo
for f in $FORMATS; do
  case "$f" in
    txz) printf -- '- \x60wine-%s-%s.tar.xz\x60 — WinRunner 自定义 Wine 归档（含完整 wine 安装树，首次安装时生成前缀与 container-pattern）\n' "$VER" "$ARCH" ;;
    whp) printf -- '- \x60wine-%s-%s.whp\x60 — 旧 WinlatorCN 组件包（历史对照，非默认产物）\n' "$VER" "$ARCH" ;;
  esac
done
echo "- \`SHA256SUMS.txt\` — 校验和"
echo "- \`patch-log.txt\` — 补丁执行明细"
echo
echo "### 安装"
echo
echo "- WinRunner（mihsian77/WinRunner）：设置 → Install Wine，选择 \`wine-${VER}-${ARCH}.tar.xz\`；首次启动时由包内 wine 生成前缀与 container-pattern"
echo "- 旧 WinlatorCN 历史对照：仅保留 \`scripts/package-whp.sh\` 可手工打 \`.whp\`，默认工作流不再产出"
