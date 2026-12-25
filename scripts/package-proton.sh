#!/usr/bin/env bash
# ==============================================================================
# package-proton.sh - bionic Proton WCP 双格式打包（Winlator-Ludashi）
#
# 产物：
# 目标：Winlator-Ludashi（StevenMXZ/Winlator-Ludashi，bionic，x86_64 + arm64ec）
#   proton-<ver>-<arch>.wcp      zstd 外层，profile type=Proton
#   proton-wine-<ver>-<arch>.wcp.xz  xz 外层，profile type=Wine
#
# 用法：
#   package-proton.sh --install-dir <安装树> --arch x86_64|arm64ec --version 11.0-2
#                     --prefix-pack <prefixPack.txz> --outdir <输出目录>
# ==============================================================================
set -euo pipefail

INSTALL_DIR=""
ARCH=""
VERSION=""
PREFIX_PACK=""
OUTDIR=""

while [ $# -gt 0 ]; do
  case "$1" in
    --install-dir) INSTALL_DIR="$2"; shift 2 ;;
    --arch)        ARCH="$2"; shift 2 ;;
    --version)     VERSION="$2"; shift 2 ;;
    --prefix-pack) PREFIX_PACK="$2"; shift 2 ;;
    --outdir)      OUTDIR="$2"; shift 2 ;;
    *) echo "未知参数: $1"; exit 2 ;;
  esac
done

[ -d "$INSTALL_DIR/bin" ] || { echo "ERROR: 安装树不完整: $INSTALL_DIR/bin"; exit 2; }
case "$ARCH" in x86_64|arm64ec) ;; *) echo "ERROR: arch 必须是 x86_64 或 arm64ec"; exit 2 ;; esac
[ -n "$VERSION" ] || { echo "ERROR: 缺少 --version"; exit 2; }
[ -f "$PREFIX_PACK" ] || { echo "ERROR: prefixPack 不存在: $PREFIX_PACK"; exit 2; }
OUTDIR="${OUTDIR:-$(pwd)}"
mkdir -p "$OUTDIR"

STAGING="$(mktemp -d)"

cp -a "$INSTALL_DIR/bin" "$INSTALL_DIR/lib" "$INSTALL_DIR/share" "$STAGING/"
cp "$PREFIX_PACK" "$STAGING/prefixPack.txz"

# 上游 prefixPack 不保证带 .wine/.update-timestamp（arm64ec 的就没有，x86_64 的有），
# CN/ludashi 系 app 打开容器会读该文件且不判空，缺失走 wineboot 更新流程会出问题。
# 这里统一注入 disable 标记，已有则不动（幂等），不让上游差异漏进包里。
PPWORK="$(mktemp -d)"
trap 'rm -rf "$STAGING" "$PPWORK"' EXIT
tar -xf "$STAGING/prefixPack.txz" -C "$PPWORK"
if [ ! -f "$PPWORK/.wine/.update-timestamp" ]; then
  printf 'disable\n' > "$PPWORK/.wine/.update-timestamp"
  echo "==> [proton] 注入 .wine/.update-timestamp（上游缺失）"
fi
(
  shopt -s dotglob nullglob
  entries=("$PPWORK"/*)
  names=()
  for e in "${entries[@]}"; do names+=("${e##*/}"); done
  [ "${#names[@]}" -gt 0 ] || { echo "ERROR: prefixPack 展开为空"; exit 1; }
  tar --owner=0 --group=0 -C "$PPWORK" -cJf "$STAGING/prefixPack.txz" "${names[@]}"
)

write_profile() {
  local type="$1"
  # 上游约定：Proton 型 versionCode=1，Wine 型=0
  local code=1
  [ "$type" = "Wine" ] && code=0
  cat > "$STAGING/profile.json" <<EOF
{
  "type": "${type}",
  "versionName": "${VERSION}-${ARCH}",
  "versionCode": ${code},
  "description": "Proton ${VERSION} ${ARCH} bionic - Valve wine + ntsync userspace + fsync + Android fixes, SDK 28, 16KB pages",
  "files": [],
  "wine": {
    "binPath": "bin",
    "libPath": "lib",
    "prefixPack": "prefixPack.txz"
  }
}
EOF
}

PROTON_PKG="proton-${VERSION}-${ARCH}.wcp"
WINE_PKG="proton-wine-${VERSION}-${ARCH}.wcp.xz"

write_profile "Proton"
tar -I 'zstd -T0 -19' -C "$STAGING" -cf "${OUTDIR}/${PROTON_PKG}" profile.json prefixPack.txz bin lib share

write_profile "Wine"
tar -C "$STAGING" -cJf "${OUTDIR}/${WINE_PKG}" profile.json prefixPack.txz bin lib share

echo "PROTON_PKG ${OUTDIR}/${PROTON_PKG}"
echo "WINE_PKG ${OUTDIR}/${WINE_PKG}"
