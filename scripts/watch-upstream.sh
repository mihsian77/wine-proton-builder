#!/usr/bin/env bash
# ==============================================================================
# watch-upstream.sh - 上游巡检（只调 GitHub API 比 SHA/tag，不拉仓库）
#
# 1. wine-mirror/wine 新 tag → 触发 build.yml 出预发布（只跟最新缺失版本）
#    - 只认正式版 tag（wine-<x.y>），-rc/-beta 等预发布 tag 不触发
#    - 触发后记 pending，构建成功才落账；失败锁版本并报警，人工解锁
# 2. 其余上游（GameNative tag / The412Banner releases 等）监控在对话内巡检承接，
#    本脚本不再跟踪、不写 issue 评论。
#
# 状态记录在 issue「上游巡检」正文的 HTML 注释标记里，不额外提交状态文件。
# 解锁方法（构建失败修好后）：把 issue 标记 last_wine 改回上一个成功版本。
#
# 用法：watch-upstream.sh （由 watch-upstream.yml 调用，需 GH_TOKEN）
# ==============================================================================
set -euo pipefail

REPO="${GITHUB_REPOSITORY:?需要 GITHUB_REPOSITORY}"
ISSUE_TITLE="上游巡检"

# ---------- issue 状态 ----------
ISSUE_NUM="$(gh issue list -R "$REPO" --search "in:title ${ISSUE_TITLE}" --state open \
  --json number,title --jq ".[] | select(.title==\"${ISSUE_TITLE}\") | .number" | head -1 || true)"

if [ -z "$ISSUE_NUM" ]; then
  BODY="上游巡检状态（watch-upstream 工作流维护，仅构建记账，勿手改标记；监控汇报走对话，不写评论）。
<!-- watch:last_wine=0 -->
<!-- watch:pending_wine=none -->
<!-- watch:pending_run=none -->"
  ISSUE_NUM="$(gh issue create -R "$REPO" --title "$ISSUE_TITLE" --body "$BODY" --json number --jq .number)"
  echo "创建巡检 issue #$ISSUE_NUM"
fi

get_body() { gh issue view "$ISSUE_NUM" -R "$REPO" --json body --jq .body; }
BODY="$(get_body)"
get_marker() { grep -oP "<!-- watch:$1=\K[^ >]+" <<<"$BODY" | head -1 || true; }
LAST_WINE="$(get_marker last_wine)"
PENDING_WINE="$(get_marker pending_wine)"
PENDING_RUN="$(get_marker pending_run)"
PENDING_RUN="${PENDING_RUN:-none}"

set_marker() {  # set_marker <key> <value>
  NEW_BODY="$(CUR="$BODY" KEY="$1" VAL="$2" python3 -c '
import os, re
key = os.environ["KEY"]
pat = r"<!-- watch:" + key + r"=[^>]*-->"
val = "<!-- watch:" + key + "=" + os.environ["VAL"] + " -->"
cur = os.environ["CUR"]
print(re.sub(pat, val, cur) if re.search(pat, cur) else cur + "\n" + val)')"
  gh issue edit "$ISSUE_NUM" -R "$REPO" --body "$NEW_BODY" >/dev/null
  BODY="$NEW_BODY"
}

# ---------- 1. wine-mirror 新 tag ----------
# 已发布 tag（wine-<ver> 与 wine-<ver>-auto 都算已建）+ 巡检基线，取最大值
OURS="$(gh release list -R "$REPO" --limit 100 --json tagName --jq '.[].tagName' \
  | grep -oP '^wine-\K[0-9]+\.[0-9]+' || true)"
# tags 接口第一页是 2005 年的旧标签，翻页找最新太贵；
# 用 matching-refs 按 wine-1 前缀取（旧式 wine-2005xxxx 不会命中）；
# 结尾锚定引号只认正式版，wine-12.0-rc1 这类预发布 tag 不算
LATEST_TAG="$(gh api --paginate 'repos/wine-mirror/wine/git/matching-refs/tags/wine-1' \
  | grep -oP '"ref":\s*"refs/tags/wine-\K[0-9]+\.[0-9]+(?=")' | sort -uV | tail -1 || true)"

# 待确认构建先结账：只认触发时记录的 run id，成功才落账；
# 失败/取消/超时等任何 completed 非 success 终态都锁版本报警（防止每天重复烧 CI）。
parse_run_json() {
  python3 -c 'import json, sys
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(0)
print(d.get("databaseId", ""))
print(d.get("status", ""))
print(d.get("conclusion") or "")'
}
SKIP_WINE=0
if [ -n "$PENDING_WINE" ] && [ "$PENDING_WINE" != "none" ]; then
  RUN_JSON=""
  RUN_ID=""
  if [ "$PENDING_RUN" != "none" ]; then
    RUN_ID="$PENDING_RUN"
    RUN_JSON="$(gh run view "$PENDING_RUN" -R "$REPO" --json databaseId,status,conclusion 2>/dev/null || true)"
  else
    # 兼容没有 pending_run 标记的旧状态：退回最新 build.yml run，并补绑 run id
    RUN_JSON="$(gh run list -R "$REPO" --workflow build.yml --limit 1 \
      --json databaseId,status,conclusion --jq '.[0]' 2>/dev/null || true)"
    if [ -n "$RUN_JSON" ] && [ "$RUN_JSON" != "null" ]; then
      readarray -t META < <(parse_run_json <<<"$RUN_JSON")
      RUN_ID="${META[0]:-}"
      [ -n "$RUN_ID" ] && set_marker pending_run "$RUN_ID"
    fi
  fi

  if [ -z "$RUN_JSON" ] || [ "$RUN_JSON" = "null" ]; then
    echo "⚠️ 找不到 wine-${PENDING_WINE} 的待结账构建记录（pending_run=${PENDING_RUN}），保持待结账，人工核查"
    SKIP_WINE=1
  else
    readarray -t META < <(parse_run_json <<<"$RUN_JSON")
    RUN_STATUS="${META[1]:-}"
    RUN_CONC="${META[2]:-}"
    if [ "$RUN_STATUS" = "completed" ]; then
      if [ "$RUN_CONC" = "success" ]; then
        set_marker last_wine "$PENDING_WINE"
        set_marker pending_wine none
        set_marker pending_run none
        LAST_WINE="$PENDING_WINE"
        SKIP_WINE=1
        echo "wine-${PENDING_WINE} 构建成功（run #${RUN_ID}），已落账。"
      else
        set_marker last_wine "$PENDING_WINE"
        set_marker pending_wine none
        set_marker pending_run none
        LAST_WINE="$PENDING_WINE"
        SKIP_WINE=1
        echo "⚠️ wine-${PENDING_WINE} 构建结束但结论为 ${RUN_CONC:-unknown}（run #${RUN_ID}），版本已锁定不再自动重试。修好后把标记 last_wine 改回上一成功版本即可解锁。"
        echo "wine-${PENDING_WINE} 构建未成功（${RUN_CONC:-unknown}），锁定报警"
      fi
    else
      echo "wine-${PENDING_WINE} 构建进行中（${RUN_STATUS:-unknown}，run #${RUN_ID}），下轮再结账"
      SKIP_WINE=1
    fi
  fi
fi

if [ -n "$LATEST_TAG" ] && [ "${SKIP_WINE:-0}" != "1" ]; then
  BASE="$(printf '%s\n%s\n' "$OURS" "$LAST_WINE" | grep -v '^0$' | sort -uV | tail -1)"
  BASE="${BASE:-0}"
  if [ "$(printf '%s\n%s\n' "$BASE" "$LATEST_TAG" | sort -V | tail -1)" != "$BASE" ]; then
    echo "wine-mirror 发布 wine-${LATEST_TAG}（基线 ${BASE}），触发构建（预发布 wine-${LATEST_TAG}-auto）..."
    PREV_RUN_ID="$(gh run list -R "$REPO" --workflow build.yml --limit 1 \
      --json databaseId --jq '.[0].databaseId // 0' 2>/dev/null || echo 0)"
    case "$PREV_RUN_ID" in ''|*[!0-9]*) PREV_RUN_ID=0 ;; esac
    gh workflow run build.yml -R "$REPO" \
      -f versions="$LATEST_TAG" -f profile=enhanced -f publish=true -f prerelease=true
    RUN_ID=""
    for _ in $(seq 1 15); do
      sleep 2
      RUN_ID="$(gh run list -R "$REPO" --workflow build.yml --event workflow_dispatch --limit 20 \
        --json databaseId,event --jq "map(select(.event == \"workflow_dispatch\" and .databaseId > ${PREV_RUN_ID})) | map(.databaseId) | min // empty" 2>/dev/null || true)"
      [ -n "$RUN_ID" ] && break
    done
    set_marker pending_wine "$LATEST_TAG"
    if [ -n "$RUN_ID" ]; then
      set_marker pending_run "$RUN_ID"
      echo "已触发并记录构建 run #${RUN_ID}。"
    else
      set_marker pending_run none
      echo "WARNING: 触发成功但未捕获到新构建 run id，下轮按最新 build.yml run 兜底结账。"
    fi
  else
    echo "wine-mirror 无新版本（基线 $BASE）"
  fi
fi
