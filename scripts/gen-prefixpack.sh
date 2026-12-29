#!/usr/bin/env bash
# ==============================================================================
# gen-prefixpack.sh - 生成真实可用的 prefixPack（中文环境）
#
# 用刚编译出来的 wine 执行 wineboot，而不是宿主机 apt 装的那套，
# 否则注册表版本与产物不一致。输出未压缩 tar，根目录为 .wine/。
#
# 用法：
#   gen-prefixpack.sh --wine-prefix <安装目录> --output <输出.tar>
#                     [--fonts <字体目录>] [--workdir <临时目录>]
# ==============================================================================
set -euo pipefail

WINE_PREFIX=""
OUTPUT=""
FONT_DIR=""
WORK=""

while [ $# -gt 0 ]; do
  case "$1" in
    --wine-prefix) WINE_PREFIX="$2"; shift 2 ;;
    --output)      OUTPUT="$2"; shift 2 ;;
    --fonts)       FONT_DIR="$2"; shift 2 ;;
    --workdir)     WORK="$2"; shift 2 ;;
    *) echo "未知参数: $1"; exit 2 ;;
  esac
done

[ -n "${WINE_PREFIX}" ] || { echo "ERROR: 必须指定 --wine-prefix"; exit 2; }
[ -x "${WINE_PREFIX}/bin/wine" ] || { echo "ERROR: ${WINE_PREFIX}/bin/wine 不存在"; exit 2; }
[ -n "${OUTPUT}" ] || { echo "ERROR: 必须指定 --output"; exit 2; }
[ -n "${WORK}" ] || WORK="$(mktemp -d)"

rm -rf "${WORK}"
mkdir -p "${WORK}"
export WINEPREFIX="${WORK}/.wine"
export WINEDEBUG=-all
export WINEDLLOVERRIDES="mscoree,mshtml="
export PATH="${WINE_PREFIX}/bin:${PATH}"
# 让 wineboot 直接使用目标环境用户名，避免 runners 目录/注册表写入构建机用户名
export USER=xuser
export LOGNAME=xuser

echo "==> [prefix] 准备 wineserver socket 目录"
# 目标源码把 socket 目录写死为 Android rootfs 路径
# (server/request.c, dlls/ntdll/unix/server.c)，宿主上必须预先存在
WINE_TMP="/data/data/com.winlator/files/rootfs/tmp"
if [ ! -d "${WINE_TMP}" ]; then
  mkdir -p "${WINE_TMP}" 2>/dev/null || sudo mkdir -p "${WINE_TMP}" 2>/dev/null || true
  chmod 1777 "${WINE_TMP}" 2>/dev/null || sudo chmod 1777 "${WINE_TMP}" 2>/dev/null || true
  echo "  已创建: ${WINE_TMP}"
fi

echo "==> [prefix] wineboot 初始化"
BOOT_LOG="${WORK}/wineboot.log"
if command -v xvfb-run >/dev/null 2>&1; then
  timeout 1800 xvfb-run -a "${WINE_PREFIX}/bin/wine" wineboot -u >"${BOOT_LOG}" 2>&1 || true
else
  timeout 1800 "${WINE_PREFIX}/bin/wine" wineboot -u >"${BOOT_LOG}" 2>&1 || true
fi

if [ ! -d "${WINEPREFIX}/drive_c/windows/system32" ]; then
  echo "ERROR: prefix 不完整，缺少 drive_c/windows/system32"
  tail -30 "${BOOT_LOG}" 2>/dev/null || true
  exit 1
fi

echo "==> [prefix] 关停 wineserver，等待注册表落盘"
[ -x "${WINE_PREFIX}/bin/wineserver" ] && timeout 120 "${WINE_PREFIX}/bin/wineserver" -k >/dev/null 2>&1 || true
for _ in $(seq 1 30); do
  { [ -f "${WINEPREFIX}/system.reg" ] && [ -f "${WINEPREFIX}/user.reg" ]; } && break
  sleep 2
done
[ -f "${WINEPREFIX}/system.reg" ] || { echo "ERROR: 缺少 system.reg"; ls -la "${WINEPREFIX}" | head -20; exit 1; }
[ -f "${WINEPREFIX}/user.reg" ]   || { echo "ERROR: 缺少 user.reg";   exit 1; }

echo "==> [prefix] 中文代码页 / 区域"
SYSREG="${WINEPREFIX}/system.reg"
USERREG="${WINEPREFIX}/user.reg"

sed -i 's/"ACP"="1252"/"ACP"="936"/' "$SYSREG"
sed -i 's/"OEMCP"="437"/"OEMCP"="936"/' "$SYSREG"
sed -i 's/"Default"="0409"/"Default"="0804"/' "$SYSREG"
sed -i 's/"InstallLanguage"="0409"/"InstallLanguage"="0804"/' "$SYSREG"

python3 - "$SYSREG" <<'PYEOF'
import re, sys
p = sys.argv[1]
with open(p, encoding='utf-8', errors='replace') as f:
    content = f.read()

# wineboot 会按实际写出的系统键名生成 ControlSet001/002 或 CurrentControlSet
pattern = r'\[System\\+(?:CurrentControlSet|ControlSet\d+)\\+Control\\+Nls\\+Locale\][^\[]*'

def fix_locale(m):
    return m.group(0).replace('@="00000409"', '@="00000804"', 1)

content, n = re.subn(pattern, fix_locale, content, count=1, flags=re.DOTALL)
if n != 1:
    print("ERROR: system.reg 未找到 Nls\\Locale 块", file=sys.stderr)
    sys.exit(1)
with open(p, 'w', encoding='utf-8') as f:
    f.write(content)
PYEOF
sed -i 's/"Locale"="00000409"/"Locale"="00000804"/' "$SYSREG" || true

sed -i 's/"MS Shell Dlg"="Tahoma"/"MS Shell Dlg"="Noto Sans CJK SC"/' "$SYSREG" || true
sed -i 's/"MS Shell Dlg 2"="Tahoma"/"MS Shell Dlg 2"="Noto Sans CJK SC"/' "$SYSREG" || true
sed -i -E 's/^"Locale"=(dword:[0-9a-fA-F]+|"[^"]*")/"Locale"=dword:00000804/' "$USERREG" || true
sed -i -E 's/^"Codepages"="[^"]*"/"Codepages"="936,437"/' "$USERREG" || true
sed -i 's/"LocaleName"="en-US"/"LocaleName"="zh-CN"/' "$USERREG" || true
sed -i 's/"sLanguage"="ENU"/"sLanguage"="CHS"/' "$USERREG" || true
grep -q '^"Locale"=dword:00000804' "$USERREG" || echo "  WARNING: user.reg Locale 未改成 00000804"
grep -q '^"Codepages"="936,437"' "$USERREG" || echo "  WARNING: user.reg Codepages 未改成 936,437"

echo "==> [prefix] 补齐前缀字体与注册表字体路径"
FONTSDIR="${WINEPREFIX}/drive_c/windows/Fonts"
mkdir -p "${FONTSDIR}"
BUILTIN_COUNT=0
if [ -d "${WINE_PREFIX}/share/wine/fonts" ]; then
  for f in "${WINE_PREFIX}/share/wine/fonts"/*.ttf "${WINE_PREFIX}/share/wine/fonts"/*.otf "${WINE_PREFIX}/share/wine/fonts"/*.ttc; do
    [ -f "$f" ] || continue
    cp "$f" "${FONTSDIR}/"
    BUILTIN_COUNT=$((BUILTIN_COUNT + 1))
  done
fi
echo "  复制 Wine 自带字体 ${BUILTIN_COUNT} 个文件到前缀"

if [ -n "${FONT_DIR}" ] && [ -d "${FONT_DIR}" ]; then
  echo "==> [prefix] 注入中文字体"
  COUNT=0
  for f in "${FONT_DIR}"/*.otf "${FONT_DIR}"/*.ttf "${FONT_DIR}"/*.ttc; do
    [ -f "$f" ] || continue
    cp "$f" "${FONTSDIR}/"
    COUNT=$((COUNT + 1))
  done
  echo "  注入 ${COUNT} 个字体文件"
else
  echo "  WARNING: 未提供字体目录，中文可能显示为方块"
fi

# 把 wineboot 写入的构建机字体路径改到前缀 Fonts，丢弃前缀中不存在的宿主字体条目，
# 并清理构建机用户名/主机名，保证 prefix 自包含且不泄漏构建环境路径。
python3 - "$SYSREG" "$USERREG" "$FONTSDIR" "${WINEPREFIX}/drive_c/users" <<'PYEOF'
import os, re, shutil, sys

sysreg, userreg, fontsdir, usersdir = sys.argv[1:5]

# wineboot 可能按构建机 passwd 建 users/runner；统一迁移到目标环境的 xuser
runner = os.path.join(usersdir, 'runner')
xuser = os.path.join(usersdir, 'xuser')
if os.path.isdir(runner):
    if not os.path.exists(xuser):
        os.rename(runner, xuser)
    else:
        for name in os.listdir(runner):
            src = os.path.join(runner, name)
            dst = os.path.join(xuser, name)
            if os.path.isdir(src):
                shutil.copytree(src, dst, dirs_exist_ok=True)
            else:
                shutil.copy2(src, dst)
        shutil.rmtree(runner)

# 只有真正注入前缀的字体才保留注册表项；其它宿主字体条目是死路径
allowed = set()
if os.path.isdir(fontsdir):
    for fn in os.listdir(fontsdir):
        if re.fullmatch(r'Noto(?:Sans|Serif)CJK-(?:Regular|Bold)\.ttc', fn):
            allowed.add(fn)

def fix_font_line(line):
    m = re.search(r'"([^"]*)"(\r?\n)?$', line)
    if not m:
        return line, False
    val = m.group(1)
    if 'unix' not in val.lower() or 'fonts' not in val.lower() or '=' not in line:
        return line, False
    norm = val.replace('\\\\', '\\')
    base = norm.rstrip('\\').split('\\')[-1]
    if base in allowed:
        newval = ('C:\\windows\\Fonts\\' + base).replace('\\', '\\\\')
        return line[:m.start(1)] + newval + line[m.end(1):], True
    return None, False

for p in (sysreg, userreg):
    with open(p, encoding='utf-8', errors='replace') as f:
        content = f.read()
    # Wine 自带字体路径：wine_build/share/wine/fonts -> C:\windows\Fonts
    for old, new in [
        ('\\\\??\\\\unix\\\\tmp\\\\wine_build\\\\share\\\\wine\\\\fonts\\\\', 'C:\\\\windows\\\\Fonts\\\\'),
        ('\\??\\unix\\tmp\\wine_build\\share\\wine\\fonts\\', 'C:\\windows\\Fonts\\'),
    ]:
        content = content.replace(old, new)
    out = []
    rewritten = dropped = 0
    for line in content.splitlines(keepends=True):
        if line.lstrip().startswith('"') and '=' in line:
            newline, did_rewrite = fix_font_line(line)
            if newline is None:
                dropped += 1
                continue
            if did_rewrite:
                rewritten += 1
            out.append(newline)
        else:
            out.append(line)
    content = ''.join(out)
    # 构建机路径和身份信息替换为目标环境值
    content = content.replace('users\\\\runner', 'users\\\\xuser').replace('users/runner', 'users/xuser')
    if os.path.basename(p) == 'system.reg':
        content = re.sub(r'"ComputerName"="[^"]*"', '"ComputerName"="WINLATOR-PC"', content)
        content = re.sub(r'"Hostname"="[^"]*"', '"Hostname"="winlator-pc"', content)
    else:
        content = re.sub(r'"USERNAME"="[^"]*"', '"USERNAME"="xuser"', content)
        content = re.sub(r'"USERDOMAIN"="[^"]*"', '"USERDOMAIN"="WINLATOR-PC"', content)
        content = re.sub(r'"LOGONSERVER"="[^"]*"', lambda m: '"LOGONSERVER"="' + chr(92) * 2 + 'WINLATOR-PC"', content)
    if 'wine_build' in content:
        print(f"ERROR: {p} 仍有 wine_build 路径残留", file=sys.stderr)
        sys.exit(1)
    if 'runner' in content.lower():
        print(f"ERROR: {p} 仍有构建机用户名/主机名残留", file=sys.stderr)
        sys.exit(1)
    if 'unix\\\\usr\\\\share\\\\fonts' in content or 'unix/usr/share/fonts' in content:
        print(f"ERROR: {p} 仍有宿主字体路径残留", file=sys.stderr)
        sys.exit(1)
    with open(p, 'w', encoding='utf-8') as f:
        f.write(content)
    print(f"  {os.path.basename(p)}: 字体项重写 {rewritten}，清理宿主字体项 {dropped}")

with open(sysreg, encoding='utf-8', errors='replace') as f:
    syscontent = f.read()
if 'C:\\\\windows\\\\Fonts\\\\Noto' not in syscontent:
    print("ERROR: system.reg 未登记任何前缀内 Noto CJK 字体", file=sys.stderr)
    sys.exit(1)
PYEOF

rm -rf "${WINEPREFIX}/dosdevices"/* 2>/dev/null || true

# 旧 glibc 容器（WinlatorCN 等）打开容器时会读 .wine/.update-timestamp 且不判空，缺失必崩；WinRunner 前缀由端上生成；
# 预写 "disable\n"（app 自装 wine 后写入的值），表示跳过前缀更新检查
printf 'disable\n' > "${WINEPREFIX}/.update-timestamp"

echo "==> [prefix] 打包"
mkdir -p "$(dirname "${OUTPUT}")"
tar -cf "${OUTPUT}" -C "${WORK}" .wine
# 先落清单再 grep：tar -tf | grep -q 在 pipefail 下有假阴性——
# grep 命中即关管道，tar 收 SIGPIPE 返回 141，整条流水线判失败，
# 会把实际存在的文件误报成结构异常（11.23 就栽在这）
LISTING="${WORK}/tar-listing.txt"
tar -tf "${OUTPUT}" > "${LISTING}"
if ! grep -q "\.wine/system\.reg$" "${LISTING}"; then
  echo "ERROR: tar 结构异常，未包含 .wine/system.reg"
  head -10 "${LISTING}"
  exit 1
fi
if ! grep -q "\.wine/\.update-timestamp$" "${LISTING}"; then
  echo "ERROR: tar 结构异常，未包含 .wine/.update-timestamp"
  head -10 "${LISTING}"
  exit 1
fi
echo "PREFIX_OK ${OUTPUT} $(du -h "${OUTPUT}" | cut -f1)"
