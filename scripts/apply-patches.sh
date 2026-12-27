#!/usr/bin/env bash
# ==============================================================================
# apply-patches.sh - 按 manifest.tsv 分级应用补丁
#
# 行为：
#   - core 补丁任何 profile 都打；enhanced 是各增强档的公共基线；
#     compat/decode 为场景扩展档，分别追加 compat/decode tier 补丁
#   - 每件先 -R --dry-run 判已应用（记 ALREADY），再 --dry-run 预检后应用
#   - critical=yes 应用失败 → 构建失败（关键补丁跳过=失败，不许静默丢）
#   - critical=no  应用失败 → 记 SKIPPED 跳过
#   - since/until 基线区间不匹配 → 记 SKIPPED（version_mismatch），不算失败
#   - 全程写 patch-log：APPLIED|SKIPPED|ALREADY|FAILED|文件名|critical=x
#
# 用法：
#   apply-patches.sh --srcdir <wine源码> --patches <patches目录>
#                    --profile core|enhanced|compat|decode [--version X.Y] [--log 文件]
#                    [--manifest 清单路径] [--strict]
#   --manifest 用于 Proton 等独立补丁清单；--strict 使用 --fuzz=0，拒绝靠模糊上下文命中
# ==============================================================================
set -euo pipefail

SRC=""
PATCHES=""
PROFILE="enhanced"
VERSION=""
LOG="patch-log.txt"
MANIFEST_ARG=""
STRICT=0

while [ $# -gt 0 ]; do
  case "$1" in
    --srcdir)   SRC="$2"; shift 2 ;;
    --patches)  PATCHES="$2"; shift 2 ;;
    --profile)  PROFILE="$2"; shift 2 ;;
    --version)  VERSION="$2"; shift 2 ;;
    --log)      LOG="$2"; shift 2 ;;
    --manifest) MANIFEST_ARG="$2"; shift 2 ;;
    --strict)   STRICT=1; shift ;;
    *) echo "未知参数: $1"; exit 2 ;;
  esac
done

[ -n "${SRC}" ]      || { echo "ERROR: 必须指定 --srcdir"; exit 2; }
[ -n "${PATCHES}" ]  || { echo "ERROR: 必须指定 --patches"; exit 2; }
[ -d "${SRC}" ]      || { echo "ERROR: ${SRC} 不是目录"; exit 2; }
MANIFEST="${MANIFEST_ARG:-${PATCHES}/manifest.tsv}"
[ -f "${MANIFEST}" ] || { echo "ERROR: 缺少 ${MANIFEST}"; exit 2; }

case "${PROFILE}" in core|enhanced|compat|decode) ;; *) echo "ERROR: --profile 只能 core/enhanced/compat/decode"; exit 2 ;; esac

# 只取 x.y 做区间比较（versions 入参可能是列表或带后缀，取第一个版本）
VER="$(printf '%s' "${VERSION}" | grep -oP '^[0-9]+\.[0-9]+' | head -1 || true)"

: > "${LOG}"
A=0; S=0; L=0

apply_one() {
  local file="$1" tier="$2" crit="$3"
  local path="${PATCHES}/${file}"
  local name="${file}"
  if [ ! -f "${path}" ]; then
    echo "FAILED|${name}|critical=${crit}|file_missing" >> "${LOG}"
    echo "ERROR: 登记的补丁文件不存在 ${name}（manifest 与文件不一致）" >&2
    exit 1
  fi
  local fuzz_args=()
  [ "${STRICT}" = 1 ] && fuzz_args=(--fuzz=0)
  if patch -d "${SRC}" -p1 -R --dry-run "${fuzz_args[@]}" < "${path}" >/dev/null 2>&1; then
    echo "ALREADY|${name}|critical=${crit}" >> "${LOG}"; L=$((L+1)); return 0
  fi
  if patch -d "${SRC}" -p1 --forward --dry-run "${fuzz_args[@]}" < "${path}" >/dev/null 2>&1; then
    patch -d "${SRC}" -p1 --forward "${fuzz_args[@]}" < "${path}" >/dev/null
    echo "APPLIED|${name}|critical=${crit}" >> "${LOG}"; A=$((A+1)); return 0
  fi
  if [ "${crit}" = yes ]; then
    echo "FAILED|${name}|critical=yes" >> "${LOG}"
    echo "ERROR: 关键补丁 ${name} 应用失败，上游上下文可能已变化，不能跳过" >&2
    exit 1
  fi
  echo "SKIPPED|${name}|critical=${crit}" >> "${LOG}"
  echo "WARN: 可选补丁 ${name} 未应用，已跳过"
  S=$((S+1))
}

# 注意：tab 属于 IFS 空白符，连续 tab 会吞掉 until 这类空字段导致列错位；
# 先把 tab 转成 \x1f 再按非空白 IFS 切列，空字段才能保住。
while IFS=$'\037' read -r file tier since until crit note; do
  case "${file}" in ''|'#'*) continue ;; esac
  case "${tier}" in core|enhanced|compat|decode) ;; *) echo "ERROR: manifest 列错位或 tier 非法: ${file}"; exit 2 ;; esac
  case "${crit}" in yes|no) ;; *) echo "ERROR: manifest 列错位或 critical 非法: ${file}"; exit 2 ;; esac
  # profile 过滤：core 恒打；enhanced 进所有增强档；compat/decode 仅对应场景档追加
  case "${PROFILE}" in
    core)     [ "${tier}" = core ] ;;
    enhanced) [ "${tier}" = core ] || [ "${tier}" = enhanced ] ;;
    compat)   [ "${tier}" = core ] || [ "${tier}" = enhanced ] || [ "${tier}" = compat ] ;;
    decode)   [ "${tier}" = core ] || [ "${tier}" = enhanced ] || [ "${tier}" = decode ] ;;
  esac || continue
  # 基线区间过滤（--version 未给则不启用 gating）
  if [ -n "${VER}" ]; then
    if [ -n "${since}" ] && [ "$(printf '%s\n%s\n' "${since}" "${VER}" | sort -V | head -1)" != "${since}" ]; then
      echo "SKIPPED|${file}|critical=${crit}|version_mismatch" >> "${LOG}"; S=$((S+1)); continue
    fi
    if [ -n "${until}" ] && [ "$(printf '%s\n%s\n' "${until}" "${VER}" | sort -V | tail -1)" != "${until}" ]; then
      echo "SKIPPED|${file}|critical=${crit}|version_mismatch" >> "${LOG}"; S=$((S+1)); continue
    fi
  fi
  apply_one "${file}" "${tier}" "${crit}"
done < <(tr '\t' '\037' < "${MANIFEST}")

echo "PATCH_LOG_OK applied=${A} skipped=${S} already=${L}"
echo "  log: ${LOG}"
