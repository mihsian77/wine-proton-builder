#!/usr/bin/env bash
# ==============================================================================
# check-zh-cn.sh - 校验 zh_CN 翻译文件与内置 PE 中文资源
#
# 用法：
#   check-zh-cn.sh po <po/zh_CN.po>
#   check-zh-cn.sh pe <notepad.exe> [更多 PE...]
# ==============================================================================
set -euo pipefail

MODE="${1:-}"
case "$MODE" in
  po)
    [ $# -eq 2 ] || { echo "用法: $0 po <po/zh_CN.po>" >&2; exit 2; }
    [ -f "$2" ] || { echo "ERROR: 文件不存在: $2" >&2; exit 2; }
    command -v msgfmt >/dev/null 2>&1 || { echo "ERROR: 缺少 msgfmt（gettext）" >&2; exit 1; }
    msgfmt --check -o /dev/null "$2"
    python3 - "$2" <<'PY'
import re, sys
text = open(sys.argv[1], encoding='utf-8').read()
expected = {
    'Start': '开始',
    'Libraries': '库',
    'Graphics': '图形',
}
for msgid, msgstr in expected.items():
    pat = re.compile(r'^msgid "' + re.escape(msgid) + r'"\nmsgstr "([^"]*)"$', re.M)
    found = pat.findall(text)
    if found != [msgstr]:
        print(f'ERROR: 术语校验失败 {msgid!r}: 期望 {msgstr!r}，实际 {found!r}', file=sys.stderr)
        sys.exit(1)
for msgid in ('IYUV codec', 'Intel Indeo IYUV codec'):
    pat = re.compile(r'^msgid "' + re.escape(msgid) + r'"\nmsgstr "([^"]*)"$', re.M)
    found = pat.findall(text)
    if len(found) > 1 or (found and not found[0].strip()):
        print(f'ERROR: 空翻译 {msgid!r}: {found!r}', file=sys.stderr)
        sys.exit(1)
print('ZH_CN_PO_OK')
PY
    ;;
  pe)
    shift
    [ $# -ge 1 ] || { echo "用法: $0 pe <notepad.exe> [...]" >&2; exit 2; }
    python3 - "$@" <<'PY'
import sys, pathlib
needles = [s.encode('utf-16le') for s in ('文件(&F)', '编辑(&E)', '帮助(&H)')]
for name in sys.argv[1:]:
    data = pathlib.Path(name).read_bytes()
    missing = [n.decode('utf-16le') for n in needles if n not in data]
    if missing:
        print(f'ERROR: {name} 缺少中文资源: {missing}', file=sys.stderr)
        sys.exit(1)
print('ZH_CN_PE_OK', len(sys.argv) - 1)
PY
    ;;
  *)
    echo "用法: $0 po <po/zh_CN.po> | pe <pe...>" >&2
    exit 2
    ;;
esac
