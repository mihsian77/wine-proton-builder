#!/usr/bin/env bash
# ==============================================================================
# package-winrunner.sh - WinRunner 自定义 Wine 归档打包
#
# 目标：mihsian77/WinRunner（Android glibc WoW64，applicationId com.moon.win）
# 产物：wine-<ver>-x86_64.tar.xz
#   - XZ 压缩的 tar，顶层目录 wine-<ver>/，内含 bin/ lib/ share/
#   - WinRunner 通过 设置 -> Install Wine 选择该文件；解包后运行 `wine --version`
#     识别版本，并在首次启动时自行生成前缀与 container-pattern，无需 prefixPack。
#
# WinRunner 的 applicationId com.moon.win 与 com.winlator 同为 12 字节；
# glibc 路径补丁把容器 rootfs 写死为 /data/data/com.winlator/files/rootfs，
# 打包时对 ELF 做等长字节替换，避免运行时访问不存在的数据目录。
#
# 用法：
#   package-winrunner.sh --install-dir <安装树> --version 11.23 --outdir <输出目录>
#                        [--app-id com.moon.win] [--skip-version-check]
#   --skip-version-check 仅用于在较旧 glibc 的打包机上本地验证归档结构（CI 默认执行版本校验）。
# ==============================================================================
set -euo pipefail

INSTALL_DIR=""
VERSION=""
OUTDIR=""
APP_ID="com.moon.win"
ORIGIN_APP_ID="com.winlator"
SKIP_VERSION_CHECK=0

while [ $# -gt 0 ]; do
  case "$1" in
    --install-dir) INSTALL_DIR="$2"; shift 2 ;;
    --version)     VERSION="$2"; shift 2 ;;
    --outdir)      OUTDIR="$2"; shift 2 ;;
    --app-id)      APP_ID="$2"; shift 2 ;;
    --skip-version-check) SKIP_VERSION_CHECK=1; shift ;;
    *) echo "未知参数: $1"; exit 2 ;;
  esac
done

[ -d "$INSTALL_DIR/bin" ] || { echo "ERROR: 安装树不完整: $INSTALL_DIR/bin"; exit 2; }
[ -x "$INSTALL_DIR/bin/wine" ] || { echo "ERROR: 缺少可执行文件: $INSTALL_DIR/bin/wine"; exit 2; }
[ -d "$INSTALL_DIR/lib" ] || { echo "ERROR: 安装树不完整: $INSTALL_DIR/lib"; exit 2; }
[ -n "$VERSION" ] || { echo "ERROR: 缺少 --version"; exit 2; }
OUTDIR="${OUTDIR:-$(pwd)}"
mkdir -p "$OUTDIR"
OUTDIR="$(cd "$OUTDIR" && pwd)"
if [ "${#APP_ID}" -ne "${#ORIGIN_APP_ID}" ]; then
  echo "ERROR: --app-id 必须与 ${ORIGIN_APP_ID} 等长（12 字节）: ${APP_ID}"
  exit 2
fi

STAGING="$(mktemp -d)"
trap 'rm -rf "$STAGING"' EXIT
WINE_DIR="${STAGING}/wine-${VERSION}"
mkdir -p "$WINE_DIR"

echo "==> [winrunner] 组织安装树（wine-${VERSION}）"
cp -a "$INSTALL_DIR/bin" "$INSTALL_DIR/lib" "$WINE_DIR/"
[ -d "$INSTALL_DIR/share" ] && cp -a "$INSTALL_DIR/share" "$WINE_DIR/"
rm -f "$WINE_DIR"/bin/*.a 2>/dev/null || true
find "$WINE_DIR/lib" -type f \( -name '*.a' -o -name '*.def' \) -delete 2>/dev/null || true
rm -rf "$WINE_DIR/share/man" "$WINE_DIR/share/doc" 2>/dev/null || true

echo "==> [winrunner] 替换容器路径标识（${ORIGIN_APP_ID} -> ${APP_ID}）"
python3 - "$WINE_DIR" "$ORIGIN_APP_ID" "$APP_ID" <<'PYEOF'
import os, sys
root, old, new = sys.argv[1], sys.argv[2].encode(), sys.argv[3].encode()
assert len(old) == len(new), "app id 替换必须等长"
files = 0
occurrences = 0
for dirpath, dirnames, filenames in os.walk(root):
    for name in filenames:
        path = os.path.join(dirpath, name)
        if os.path.islink(path) or not os.path.isfile(path):
            continue
        with open(path, 'rb') as f:
            data = f.read()
        count = data.count(old)
        if not count:
            continue
        with open(path, 'r+b') as f:
            f.write(data.replace(old, new))
        files += 1
        occurrences += count
        print(f"  patched {os.path.relpath(path, root)}: {count}")
remaining = []
for dirpath, dirnames, filenames in os.walk(root):
    for name in filenames:
        path = os.path.join(dirpath, name)
        if os.path.islink(path) or not os.path.isfile(path):
            continue
        with open(path, 'rb') as f:
            if old in f.read():
                remaining.append(os.path.relpath(path, root))
if remaining:
    print("ERROR: 仍有未替换的旧 app id: " + ", ".join(remaining), file=sys.stderr)
    sys.exit(1)
print(f"WINRUNNER_PATH_PATCH files={files} occurrences={occurrences}")
PYEOF

echo "==> [winrunner] 校验 ELF 与 wine --version"
python3 - "$WINE_DIR/bin/wine" <<'PYEOF'
import sys
p = sys.argv[1]
with open(p, 'rb') as f:
    h = f.read(5)
if h[:4] != b'\x7fELF' or h[4] != 2:
    print("ERROR: bin/wine 不是 64 位 ELF", file=sys.stderr)
    sys.exit(1)
PYEOF
if [ "$SKIP_VERSION_CHECK" = 1 ]; then
  echo "  wine --version: skipped (--skip-version-check)"
else
  WINE_VERSION_OUT="$(WINEDEBUG=-all "$WINE_DIR/bin/wine" --version 2>/dev/null | head -1)"
  case "$WINE_VERSION_OUT" in
    wine-[0-9]*) ;;
    *) echo "ERROR: wine --version 输出异常: ${WINE_VERSION_OUT:-<empty>}"; exit 1 ;;
  esac
  echo "  wine --version: ${WINE_VERSION_OUT}"
fi

OUTPUT="${OUTDIR}/wine-${VERSION}-x86_64.tar.xz"
echo "==> [winrunner] 打包 XZ tar"
tar --owner=0 --group=0 -C "$STAGING" -cJf "$OUTPUT" "wine-${VERSION}"
echo "WINRUNNER_PKG ${OUTPUT} ($(du -h "$OUTPUT" | cut -f1))"