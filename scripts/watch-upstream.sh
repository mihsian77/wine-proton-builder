#!/usr/bin/env bash
# ==============================================================================
# watch-upstream.sh - 上游巡检（只调 GitHub API 比 SHA/tag，不拉仓库）
#
# 1. wine-mirror/wine 新 tag → 触发 build.yml 出预发布（只跟最新缺失版本）
#    - 只认正式版 tag（wine-<x.y>），-rc/-beta 等预发布 tag 不触发
#    - 触发后记 pending，构建成功才落账；失败锁版本并报警，人工解锁
# 2. The412Banner/proton-wine 新 release → 聚合成一条 issue 评论
#    （该仓活动在非默认分支，查 releases 比查默认分支 commits 稳）
#
# 状态记录在 issue「上游巡检」正文的 HTML 注释标记里，不额外提交状态文件。
# 解锁方法（构建失败修好后）：把 issue 标记 last_wine 改回上一个成功版本。
#
# 用法：watch-upstream.sh （由 watch-upstream.yml 调用，需 GH_TOKEN）
# ==============================================================================
set -euo pipefail

REPO="${GITHUB_REPOSITORY:?需要 GITHUB_REPOSITORY}"
ISSUE_TITLE="上游巡检"
BANNER_REPO="The412Banner/proton-wine"

# ---------- issue 状态 ----------
ISSUE_NUM="$(gh issue list -R "$REPO" --search "in:title ${ISSUE_TITLE}" --state open \
  --json number,title --jq ".[] | select(.title==\"${ISSUE_TITLE}\") | .number" | head -1 || true)"

if [ -z "$ISSUE_NUM" ]; then
  BODY="上游巡检状态（watch-upstream 工作流维护，勿手改标记）。
<!-- watch:last_wine=0 -->
<!-- watch:pending_wine=none -->
<!-- watch:last_banner=1970-01-01T00:00:00Z -->"
  ISSUE_NUM="$(gh issue create -R "$REPO" --title "$ISSUE_TITLE" --body "$BODY" --json number --jq .number)"
  echo "创建巡检 issue #$ISSUE_NUM"
fi

get_body() { gh issue view "$ISSUE_NUM" -R "$REPO" --json body --jq .body; }
BODY="$(get_body)"
LAST_WINE="$(grep -oP '<!-- watch:last_wine=\K[^ >]+' <<<"$BODY" | head -1)"
LAST_BANNER="$(grep -oP '<!-- watch:last_banner=\K[^ >]+' <<<"$BODY" | head -1)"
PENDING_WINE="$(grep -oP '<!-- watch:pending_wine=\K[^ >]+' <<<"$BODY" | head -1)"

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

# 待确认构建先结账：成功才落账，失败锁版本报警（防止每天重复烧 CI）
if [ -n "$PENDING_WINE" ] && [ "$PENDING_WINE" != "none" ]; then
  RUN_LINE="$(gh run list -R "$REPO" --workflow build.yml --limit 1 | head -1)"
  RUN_STATUS="$(cut -f1 <<<"$RUN_LINE")"
  RUN_CONC="$(cut -f2 <<<"$RUN_LINE")"
  if [ "$RUN_CONC" = "success" ]; then
    set_marker last_wine "$PENDING_WINE"
    set_marker pending_wine none
    gh issue comment "$ISSUE_NUM" -R "$REPO" \
      --body "wine-${PENDING_WINE} 构建成功，已落账。"
    echo "wine-${PENDING_WINE} 构建成功，落账"
  elif [ "$RUN_CONC" = "failure" ]; then
    set_marker last_wine "$PENDING_WINE"
    set_marker pending_wine none
    gh issue comment "$ISSUE_NUM" -R "$REPO" \
      --body "⚠️ wine-${PENDING_WINE} 构建失败，版本已锁定不再自动重试。修好后把标记 \`last_wine\` 改回上一成功版本即可解锁。"
    echo "wine-${PENDING_WINE} 构建失败，锁定报警"
  else
    echo "wine-${PENDING_WINE} 构建进行中（${RUN_STATUS}），下轮再结账"
    SKIP_WINE=1
  fi
fi

if [ -n "$LATEST_TAG" ] && [ "${SKIP_WINE:-0}" != "1" ]; then
  BASE="$(printf '%s\n%s\n' "$OURS" "$LAST_WINE" | grep -v '^0$' | sort -uV | tail -1)"
  BASE="${BASE:-0}"
  if [ "$(printf '%s\n%s\n' "$BASE" "$LATEST_TAG" | sort -V | tail -1)" != "$BASE" ]; then
    echo "wine-mirror 新版本: $LATEST_TAG（基线 $BASE），触发构建"
    gh workflow run build.yml -R "$REPO" \
      -f versions="$LATEST_TAG" -f profile=enhanced -f publish=true -f prerelease=true
    gh issue comment "$ISSUE_NUM" -R "$REPO" \
      --body "wine-mirror 发布 \`wine-${LATEST_TAG}\`，已触发构建（预发布 \`wine-${LATEST_TAG}-auto\`）。"
    set_marker pending_wine "$LATEST_TAG"
  else
    echo "wine-mirror 无新版本（基线 $BASE）"
  fi
fi

# ---------- 2. The412Banner 新 release（聚合提醒，不自动构建） ----------
# 先用 --jq 精简成小 JSON 再进 python：整包 releases JSON 含正文，
# 塞环境变量会撞 ARG_MAX（release body 大时 126 失败）
NEW="$(gh api "repos/${BANNER_REPO}/releases?per_page=10" \
  --jq '[.[] | select(.draft|not) | {d:(.published_at // ""), tag:.tag_name, name:(.name // ""), pre:.prerelease}]' \
  | SINCE="$LAST_BANNER" python3 -c '
import json, os, sys
since = os.environ["SINCE"]
out = [(r["d"], r["tag"], r["name"], r.get("pre", False)) for r in json.load(sys.stdin) if r["d"] > since]
print(json.dumps(out, ensure_ascii=False))')"

COUNT="$(python3 -c "import json,sys;print(len(json.loads(sys.argv[1])))" "$NEW")"
if [ "$COUNT" -gt 0 ]; then
  LATEST_DATE="$(python3 -c "import json,sys;print(max(x[0] for x in json.loads(sys.argv[1])))" "$NEW")"
  {
    echo "${BANNER_REPO} 有 ${COUNT} 个新 release（聚合）："
    echo
    python3 -c '
import json, sys
for d, tag, name, r_pre in sorted(json.loads(sys.argv[1]), reverse=True):
    pre = "（预发布）" if r_pre else ""
    print(f"- `{tag}`{pre} {d} - {name}")' "$NEW"
  } > /tmp/banner-comment.md
  gh issue comment "$ISSUE_NUM" -R "$REPO" --body-file /tmp/banner-comment.md >/dev/null
  set_marker last_banner "$LATEST_DATE"
  echo "The412Banner: 记录 $COUNT 个新 release，最新 $LATEST_DATE"
else
  echo "The412Banner 无新 release（基线 $LAST_BANNER）"
fi
