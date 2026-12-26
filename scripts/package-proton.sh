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

# 清理 macOS AppleDouble 元数据（arm64ec 上游包带 100+ 个 .__* 文件，无运行作用）
find "$PPWORK" \( -name '._*' -o -name '.DS_Store' \) -type f -delete
echo "==> [proton] 已清理 macOS 元数据文件"

# 统一简体中文环境：Ludashi rootfs 自带 Z:\system\fonts 的 Noto CJK 注册项，
# 这里只改代码页/区域/字体替换；不注入字体文件，保证与上游 prefix 体积和注册表风格一致。
python3 - "$PPWORK/.wine/system.reg" "$PPWORK/.wine/user.reg" <<'PYEOF'
import re, sys
sysreg, userreg = sys.argv[1:3]

def load(p):
    with open(p, encoding='utf-8', errors='replace') as f:
        return f.read()

def save(p, s):
    with open(p, 'w', encoding='utf-8') as f:
        f.write(s)

def replace_or_fail(s, old, new, label, p):
    if old not in s:
        print(f"ERROR: {p} 未找到 {label}: {old}", file=sys.stderr)
        sys.exit(1)
    return s.replace(old, new)

s = load(sysreg)
s = replace_or_fail(s, '"ACP"="1252"', '"ACP"="936"', 'ACP', sysreg)
s = replace_or_fail(s, '"OEMCP"="437"', '"OEMCP"="936"', 'OEMCP', sysreg)
s = replace_or_fail(s, '"Default"="0409"', '"Default"="0804"', 'Default', sysreg)
s = replace_or_fail(s, '"InstallLanguage"="0409"', '"InstallLanguage"="0804"', 'InstallLanguage', sysreg)
s = s.replace('"MS Shell Dlg"="Tahoma"', '"MS Shell Dlg"="Noto Sans CJK SC"')
s = s.replace('"MS Shell Dlg 2"="Tahoma"', '"MS Shell Dlg 2"="Noto Sans CJK SC"')
s = s.replace('"Codepages"="1252,437"', '"Codepages"="936,437"')
pattern = r'\[System\\+(?:CurrentControlSet|ControlSet\d+)\\+Control\\+Nls\\+Locale\][^\[]*'
def fix_locale(m):
    return m.group(0).replace('@="00000409"', '@="00000804"', 1)
s, n = re.subn(pattern, fix_locale, s, count=1, flags=re.DOTALL)
if n != 1:
    print("ERROR: system.reg 未找到 Nls\\Locale 块", file=sys.stderr)
    sys.exit(1)
if '"ACP"="936"' not in s:
    print("ERROR: system.reg 代码页修改后校验失败", file=sys.stderr)
    sys.exit(1)
save(sysreg, s)
print("  system.reg: ACP/OEMCP=936, Locale=zh-CN, MS Shell Dlg=Noto Sans CJK SC")

u = load(userreg)
u = u.replace('"Codepages"="1252,437"', '"Codepages"="936,437"')
u = re.sub(r'(?m)^"Locale"=(?:dword:[0-9a-fA-F]+|"[^"]*")$', '"Locale"=dword:00000804', u)
u = u.replace('"LocaleName"="en-US"', '"LocaleName"="zh-CN"')
u = u.replace('"sLanguage"="ENU"', '"sLanguage"="CHS"')
replacements = [
    ('SimSun', 'Noto Serif CJK SC'), ('NSimSun', 'Noto Serif CJK SC'),
    ('SimHei', 'Noto Sans CJK SC'), ('Microsoft YaHei', 'Noto Sans CJK SC'),
    ('Microsoft YaHei UI', 'Noto Sans CJK SC'), ('DengXian', 'Noto Sans CJK SC'),
    ('KaiTi', 'Noto Serif CJK SC'), ('FangSong', 'Noto Serif CJK SC'),
    ('PMingLiU', 'Noto Serif CJK TC'), ('MingLiU', 'Noto Serif CJK TC'),
    ('Microsoft JhengHei', 'Noto Sans CJK TC'),
    ('MS Gothic', 'Noto Sans CJK JP'), ('MS PGothic', 'Noto Sans CJK JP'),
    ('MS UI Gothic', 'Noto Sans CJK JP'), ('MS Mincho', 'Noto Serif CJK JP'),
    ('MS PMincho', 'Noto Serif CJK JP'), ('Meiryo', 'Noto Sans CJK JP'),
    ('Yu Gothic', 'Noto Sans CJK JP'),
    ('Batang', 'Noto Serif CJK KR'), ('BatangChe', 'Noto Serif CJK KR'),
    ('Dotum', 'Noto Sans CJK KR'), ('DotumChe', 'Noto Sans CJK KR'),
    ('Gulim', 'Noto Sans CJK KR'), ('GulimChe', 'Noto Sans CJK KR'),
    ('Malgun Gothic', 'Noto Sans CJK KR'), ('Arial Unicode MS', 'Noto Sans CJK SC'),
]
header = '[Software\\\\Wine\\\\Fonts\\\\Replacements]'
idx = u.find(header)
if idx >= 0:
    line_end = u.find('\n', idx)
    insert = ''.join('"%s"="%s"\n' % (a, b) for a, b in replacements if ('"%s"=' % a) not in u)
    if insert:
        u = u[:line_end + 1] + insert + u[line_end + 1:]
else:
    print("WARNING: user.reg 未找到 Fonts\\Replacements，跳过字体替换", file=sys.stderr)
save(userreg, u)
print("  user.reg: Codepages=936, Locale=zh-CN, 已补充中文字体替换")
PYEOF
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
