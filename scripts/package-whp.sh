#!/usr/bin/env bash
# ==============================================================================
# package-whp.sh - 旧 WinlatorCN 组件包（.whp）打包（历史对照，默认工作流不再产出）
#
# 结构（对 hostei33/winlator-cn 的 WhpInspector/ComponentInstaller 源码核对）：
#   wine-$version/     bin/ lib/ share/
#   container-pattern-$version.tzst    prefixPack 的 zstd 压缩
#   外层：zstd，magic 28b52ffd（或 xz；wine/proton 组件包两种都识别）
#
# 目标 App 把 .whp 组件包解压到 rootfs/opt/installed-wine/，WineInfo 按顶层
# 目录名解析 identifier，并按 container-pattern-<fullVersion>.tzst 取前缀模板；
# 目录名和 pattern 名都必须与 WineInfo.fullVersion() 一致。
#
# 用法：package-whp.sh <install_prefix> <prefixPack.tar> <输出.whp> <版本> [架构]
# ==============================================================================
set -euo pipefail

INSTALL_PREFIX="${1:?用法: package-whp.sh <install_prefix> <prefixPack.tar> <输出.whp> <版本> [架构]}"
PREFIX_TAR="${2:?缺少 prefixPack.tar}"
OUTPUT="${3:?缺少输出路径}"
VERSION="${4:-11.23}"
ARCH="${5:-x86_64}"

# 脚本后面会 cd 到临时目录，输出路径必须先转成绝对路径
mkdir -p "$(dirname "${OUTPUT}")"
OUTPUT="$(cd "$(dirname "${OUTPUT}")" && pwd)/$(basename "${OUTPUT}")"
PREFIX_TAR="$(cd "$(dirname "${PREFIX_TAR}")" && pwd)/$(basename "${PREFIX_TAR}")"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "==> [whp] 组织目录结构（${ARCH}）"
WINE_DIR="${TMP}/wine-${VERSION}"
mkdir -p "${WINE_DIR}"
cp -r "${INSTALL_PREFIX}/bin" "${WINE_DIR}/"
cp -r "${INSTALL_PREFIX}/lib" "${WINE_DIR}/"
[ -d "${INSTALL_PREFIX}/share" ] && cp -r "${INSTALL_PREFIX}/share" "${WINE_DIR}/"

echo "==> [whp] 压缩 container-pattern (zstd -19)"
zstd -T0 -19 -c "${PREFIX_TAR}" > "${TMP}/container-pattern-${VERSION}.tzst"

echo "==> [whp] 清理冗余"
find "${WINE_DIR}" -type f \( -name "*.a" -o -name "*.def" \) -delete 2>/dev/null || true
rm -rf "${WINE_DIR}/share/man" "${WINE_DIR}/share/doc" "${WINE_DIR}/include" 2>/dev/null || true

CP_SIZE=$(stat -c %s "${TMP}/container-pattern-${VERSION}.tzst")
if [ "${CP_SIZE}" -lt 10485760 ]; then
  echo "ERROR: container-pattern 只有 ${CP_SIZE} 字节，prefix 生成失败"
  exit 1
fi

echo "==> [whp] 打包（外层 zstd）"
cd "${TMP}"
tar --owner=0 --group=0 -I "zstd -T0 -19" -cf "${OUTPUT}" "wine-${VERSION}" "container-pattern-${VERSION}.tzst"
echo "==> [whp] 完成: ${OUTPUT} ($(du -h "${OUTPUT}" | cut -f1))"
