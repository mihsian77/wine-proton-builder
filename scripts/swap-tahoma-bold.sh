#!/usr/bin/env bash
# ==============================================================================
# swap-tahoma-bold.sh - 可选：把源码 fonts/tahomabd.ttf 换成 Winlator 在用的字模
#
# 软失败语义：下载失败 / 文件缺失 / 校验异常都保留源码自带字模并告警，绝不阻塞构建。
# 字模文件构建期从外部公开仓库拉取（默认 brunodev85/wine-10.10-custom），
# 不进本仓；该字模许可未声明，对外发布前自行评估，默认可用 --enable false 关掉。
#
# 用法：
#   swap-tahoma-bold.sh --srcdir <wine源码> [--url <字模URL>] [--enable true|false]
# ==============================================================================
set -uo pipefail

SRC=""
URL="https://raw.githubusercontent.com/brunodev85/wine-10.10-custom/master/fonts/tahomabd.ttf"
ENABLE="true"

while [ $# -gt 0 ]; do
  case "$1" in
    --srcdir) SRC="$2"; shift 2 ;;
    --url)    URL="$2"; shift 2 ;;
    --enable) ENABLE="$2"; shift 2 ;;
    *) echo "未知参数: $1"; exit 2 ;;
  esac
done

if [ "${ENABLE}" != true ]; then
  echo "TAHOMA_BOLD skipped (disabled)"; exit 0
fi
TTF="${SRC}/fonts/tahomabd.ttf"
if [ ! -d "${SRC}" ]; then
  echo "TAHOMA_BOLD skipped (no srcdir ${SRC})"; exit 0
fi
if [ ! -f "${TTF}" ]; then
  echo "TAHOMA_BOLD skipped (no ${TTF}, 保留源码自带字模)"; exit 0
fi

TMP="$(mktemp)"
trap 'rm -f "${TMP}"' EXIT
if ! curl -fsSL --retry 3 --retry-delay 2 --max-time 90 -o "${TMP}" "${URL}" || [ ! -s "${TMP}" ]; then
  echo "TAHOMA_BOLD failed_soft (下载失败，保留源码自带字模)"; exit 0
fi

OLD_SHA="$(sha256sum "${TTF}" | cut -d' ' -f1)"
NEW_SHA="$(sha256sum "${TMP}" | cut -d' ' -f1)"
if [ "${OLD_SHA}" = "${NEW_SHA}" ]; then
  echo "TAHOMA_BOLD already (${NEW_SHA})"
else
  cp "${TMP}" "${TTF}"
  echo "TAHOMA_BOLD swapped ${OLD_SHA} -> ${NEW_SHA}"
fi
exit 0
