#!/usr/bin/env bash
# ==============================================================================
# make-extras-pack.sh - 生成全功能可选运行库包（Wine Mono/Gecko、VC++、DirectX 9）
#
# 用法：
#   scripts/make-extras-pack.sh [--cache DIR] [--out DIR] [--no-download]
#
# 默认缓存 dist/extras-cache，产物 dist/extras/wine-runtime-extras.zip。
# 所有组件固定版本与 SHA-256；只下载官方地址，任一校验失败立即退出。
# 运行库包是可选扩展，不进入 WHP/WCP，也不改变 Wine 构建。
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
CACHE="${REPO_ROOT}/dist/extras-cache"
OUT="${REPO_ROOT}/dist/extras"
DOWNLOAD=1

while [ $# -gt 0 ]; do
  case "$1" in
    --cache) CACHE="$2"; shift 2 ;;
    --out)   OUT="$2"; shift 2 ;;
    --no-download) DOWNLOAD=0; shift ;;
    *) echo "未知参数: $1" >&2; exit 2 ;;
  esac
done

# filename|url|sha256|package-relative-path
COMPONENTS=(
  "wine-mono-10.1.0-x86.msi|https://dl.winehq.org/wine/wine-mono/10.1.0/wine-mono-10.1.0-x86.msi|c88c2431890bc32cacec8d7ea70e53a5ae4b95c8c55ca6e75ef8db0e4ccf1070|wine-mono/10.1.0/wine-mono-10.1.0-x86.msi"
  "wine-mono-11.3.0-x86.msi|https://dl.winehq.org/wine/wine-mono/11.3.0/wine-mono-11.3.0-x86.msi|df2dfc1665c2511882e7cabd56eafd0c0a3d94e5a7e86f969277f6c189d418d3|wine-mono/11.3.0/wine-mono-11.3.0-x86.msi"
  "wine-gecko-2.47.4-x86.msi|https://dl.winehq.org/wine/wine-gecko/2.47.4/wine-gecko-2.47.4-x86.msi|26cecc47706b091908f7f814bddb074c61beb8063318e9efc5a7f789857793d6|wine-gecko/2.47.4/wine-gecko-2.47.4-x86.msi"
  "wine-gecko-2.47.4-x86_64.msi|https://dl.winehq.org/wine/wine-gecko/2.47.4/wine-gecko-2.47.4-x86_64.msi|e590b7d988a32d6aa4cf1d8aa3aa3d33766fdd4cf4c89c2dcc2095ecb28d066f|wine-gecko/2.47.4/wine-gecko-2.47.4-x86_64.msi"
  "VC_redist.x86.exe|https://aka.ms/vs/17/release/vc_redist.x86.exe|0c09f2611660441084ce0df425c51c11e147e6447963c3690f97e0b25c55ed64|vcredist/VC_redist.x86.exe"
  "VC_redist.x64.exe|https://aka.ms/vs/17/release/vc_redist.x64.exe|cc0ff0eb1dc3f5188ae6300faef32bf5beeba4bdd6e8e445a9184072096b713b|vcredist/VC_redist.x64.exe"
  "directx_Jun2010_redist.exe|https://download.microsoft.com/download/8/4/a/84a35bf1-dafe-4ae8-82af-ad2ae20b6b14/directx_Jun2010_redist.exe|053f76dcbb28802e23341b6a787e3b0791c0fa5c8d4d011b1044172dbf89c73b|directx/directx_Jun2010_redist.exe"
)

mkdir -p "${CACHE}" "${OUT}"
for entry in "${COMPONENTS[@]}"; do
  IFS='|' read -r name url sha rel <<< "${entry}"
  file="${CACHE}/${name}"
  if [ ! -f "${file}" ]; then
    if [ "${DOWNLOAD}" -eq 0 ]; then
      echo "ERROR: 缺少缓存 ${file}（--no-download）" >&2
      exit 1
    fi
    echo "下载 ${name}"
    curl -fL --retry 3 --retry-delay 2 --continue-at - -o "${file}" "${url}"
  fi
  actual="$(sha256sum "${file}" | awk '{print $1}')"
  if [ "${actual}" != "${sha}" ]; then
    echo "ERROR: ${name} SHA-256 不符：期望 ${sha}，实际 ${actual}" >&2
    exit 1
  fi
done

STAGE="$(mktemp -d)"
trap 'rm -rf "${STAGE}"' EXIT
PACK="${STAGE}/wine-runtime-extras"
mkdir -p "${PACK}"

for entry in "${COMPONENTS[@]}"; do
  IFS='|' read -r name url sha rel <<< "${entry}"
  mkdir -p "${PACK}/$(dirname "${rel}")"
  cp "${CACHE}/${name}" "${PACK}/${rel}"
done

cat > "${PACK}/install.cmd" <<'EOF'
@echo off
setlocal enabledelayedexpansion
cd /d "%~dp0"

set MODE=%~1
if "%MODE%"=="" (
  echo Select Wine line:
  echo   1 = Wine 10.10 (Mono 10.1.0)
  echo   2 = Wine 11.23 (Mono 11.3.0)
  set /p MODE=Enter 1 or 2: 
)
if "%MODE%"=="10" set MODE=1
if "%MODE%"=="11" set MODE=2
if "%MODE%"=="1" set MONO=wine-mono\10.1.0\wine-mono-10.1.0-x86.msi
if "%MODE%"=="2" set MONO=wine-mono\11.3.0\wine-mono-11.3.0-x86.msi
if not defined MONO (
  echo Unknown selection "%MODE%".
  exit /b 2
)

echo [1/5] Wine Mono ...
msiexec /i "%MONO%" /qn /norestart
echo [2/5] Wine Gecko x86 ...
msiexec /i "wine-gecko\2.47.4\wine-gecko-2.47.4-x86.msi" /qn /norestart
echo [3/5] Wine Gecko x86_64 ...
msiexec /i "wine-gecko\2.47.4\wine-gecko-2.47.4-x86_64.msi" /qn /norestart
echo [4/5] Visual C++ 2015-2022 x86/x64 ...
"vcredist\VC_redist.x86.exe" /install /quiet /norestart
"vcredist\VC_redist.x64.exe" /install /quiet /norestart
echo [5/5] DirectX 9.0c ...
set DXDIR=%TEMP%\wine-runtime-extras-dx9
if exist "%DXDIR%" rd /s /q "%DXDIR%"
"directx\directx_Jun2010_redist.exe" /Q /T:"%DXDIR%"
if exist "%DXDIR%\DXSETUP.exe" (
  "%DXDIR%\DXSETUP.exe" /silent
) else (
  echo WARN: DirectX extraction failed; extract directx_Jun2010_redist.exe manually.
)
if exist "%DXDIR%" rd /s /q "%DXDIR%"
echo Done. Restart the container or run wineboot -u.
exit /b 0
EOF
# 改为 Windows CRLF，避免 cmd 解析异常
python3 - "${PACK}/install.cmd" <<'PY'
import sys
p=sys.argv[1]
data=open(p,'rb').read().replace(b'\r\n',b'\n').replace(b'\n',b'\r\n')
open(p,'wb').write(data)
PY

cat > "${PACK}/README.txt" <<'EOF'
Wine 运行时可选扩展包（wine-runtime-extras）
================================================

这是给 Winlator / Wine 前缀用的可选运行库包，不随 WHP/WCP 安装，也不改变 Wine 本体。
解压后把整个目录放到容器可访问的位置，在 Wine 命令窗口进入该目录执行：

  install.cmd 10    # Wine 10.10 线，安装 Wine Mono 10.1.0
  install.cmd 11    # Wine 11.23 线，安装 Wine Mono 11.3.0

install.cmd 会按顺序安装：Wine Mono、Wine Gecko（x86 + x86_64）、VC++ 2015-2022（x86 + x64）、
DirectX 9.0c 运行库。也可双击后按提示输入 1 或 2。

组件与版本：
- Wine Mono 10.1.0（x86）：匹配 Wine 10.10 源码树的 WINE_MONO_VERSION
- Wine Mono 11.3.0（x86）：匹配 Wine 11.23 源码树的 WINE_MONO_VERSION
- Wine Gecko 2.47.4（x86/x86_64）：匹配两版源码树的 GECKO_VERSION
- Microsoft Visual C++ 2015-2022 Redistributable（x86/x64，官方 aka.ms 最新版）
- Microsoft DirectX 9.0c End-User Runtime（June 2010 redist）

未包含：.NET Framework 3.5/4.8、旧版 VC++ 2005-2013、Windows 11 伪装、.NET 8/9、
第三方 DLL 替换、Tahoma Bold 字体。需要旧运行时请按游戏单独安装；不要用来源不明的 DLL 覆盖 system32。
SHA256SUMS.txt 可用于核对包内文件完整性。
EOF

(cd "${PACK}" && find . -type f ! -name SHA256SUMS.txt -print0 | sort -z | xargs -0 sha256sum | sed 's#  \./#  #' > SHA256SUMS.txt)

ZIP="${OUT}/wine-runtime-extras.zip"
rm -f "${ZIP}" "${ZIP}.sha256"
( cd "${STAGE}" && zip -q -r -9 "${ZIP}" wine-runtime-extras )
sha256sum "${ZIP}" > "${ZIP}.sha256"
echo "OK ${ZIP}"
echo "   size: $(stat -c '%s' "${ZIP}") bytes"
echo "   sha256: $(awk '{print $1}' "${ZIP}.sha256")"