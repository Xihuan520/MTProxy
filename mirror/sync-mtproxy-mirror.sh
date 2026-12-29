#!/usr/bin/env bash
# MTProxy 完整镜像同步脚本（幂等，可重复执行；不删除任何已有引用、资产或文件）
# 上游: https://github.com/TelegramMessenger/MTProxy
# 目标: https://github.com/Xihuan520/MTProxy
#
# 用法:
#   ./sync-mtproxy-mirror.sh            # 全流程
#   STAGE=fetch ./sync-mtproxy-mirror.sh   # 只跑某一步: fetch|push|meta|docs|archive|release|verify
set -euo pipefail

UPSTREAM_REPO="${UPSTREAM_REPO:-TelegramMessenger/MTProxy}"
OWNER="${OWNER:-Xihuan520}"
REPO="${REPO:-MTProxy}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WORK="${WORK:-$SCRIPT_DIR/work}"
STAGE="${STAGE:-all}"
STAMP="${STAMP:-$(date +%Y-%m-%d)}"
GITDIR="$WORK/mtproxy.git"
SRC="$WORK/src"
META="$WORK/meta"
DIST="$WORK/dist/$STAMP"
ORIGIN_URL="https://github.com/$OWNER/$REPO.git"

log() { printf '\n== %s ==\n' "$*"; }
# 显式分页拉取（gh api --paginate 在带查询串的路径上会只返回第一页，这里手工翻页）
fetch_pages() {
  local ep="$1" out="$2" page=1 n=0
  echo '[]' > "$out.part"
  while :; do
    gh api "${ep}&page=${page}" > "$out.page" 2>/dev/null || { echo '[]' > "$out.page"; }
    n=$(jq 'length' "$out.page")
    jq -s 'add' "$out.part" "$out.page" > "$out.part2" && mv "$out.part2" "$out.part"
    if [ "$n" -lt 100 ] || [ "$page" -ge 30 ]; then break; fi
    page=$((page+1))
  done
  mv "$out.part" "$out"
  rm -f "$out.page"
}
run_stage() { [ "$STAGE" = "all" ] || [ "$STAGE" = "$1" ]; }

mkdir -p "$WORK"

stage_fetch() {
  log "fetch: 上游全量引用 (heads/tags/pull)"
  if [ ! -d "$GITDIR" ]; then
    git clone --mirror "https://github.com/$UPSTREAM_REPO.git" "$GITDIR"
  fi
  cd "$GITDIR"
  git remote get-url upstream >/dev/null 2>&1 || git remote add upstream "https://github.com/$UPSTREAM_REPO.git"
  git remote get-url origin   >/dev/null 2>&1 || git remote add origin "$ORIGIN_URL"
  git remote set-url upstream "https://github.com/$UPSTREAM_REPO.git"
  git remote set-url origin "$ORIGIN_URL"
  # 只增不减：不使用 --prune，避免丢弃上游已删除但仍需归档的引用
  git fetch upstream '+refs/heads/*:refs/heads/*' '+refs/tags/*:refs/tags/*' '+refs/pull/*:refs/pull/*'
  git fetch upstream 'refs/heads/*:refs/remotes/upstream/*' || true
  echo "refs: heads=$(git for-each-ref refs/heads | wc -l) tags=$(git for-each-ref refs/tags | wc -l) pull=$(git for-each-ref refs/pull | wc -l)"
}

stage_push() {
  log "push: 主分支 / 标签 / 全部 PR 引用 → $OWNER/$REPO"
  cd "$GITDIR"
  gh repo view "$OWNER/$REPO" >/dev/null 2>&1 || \
    gh repo create "$OWNER/$REPO" --public \
      --description "MTProxy 开源完整镜像：源自 TelegramMessenger/MTProxy，保留全部分支、标签、PR 引用与完整提交历史（GPLv2/LGPLv2，署名与许可原样保留）"
  # 不加 --force：只做快进推送，绝不改写/删除已归档历史
  git push origin 'refs/heads/*:refs/heads/*' 'refs/tags/*:refs/tags/*'
  local refspecs
  refspecs=$(git for-each-ref --format='%(refname)' refs/pull | awk -F/ '{n=$3; if($4=="head") printf "%s:refs/heads/pr/%s ", $0, n; else printf "%s:refs/heads/pr/%s-merge ", $0, n}')
  [ -n "$refspecs" ] && git push origin $refspecs
  git ls-remote origin > "$WORK/remote-refs.txt"
  echo "远端引用总数: $(wc -l < "$WORK/remote-refs.txt")"
}

stage_meta() {
  log "meta: 仓库元数据 / issues / PR / 评论"
  mkdir -p "$META/issue-comments" "$META/pull-reviews"
  gh api "repos/$UPSTREAM_REPO" > "$META/repo.json"
  gh api "repos/$UPSTREAM_REPO/languages" > "$META/languages.json"
  fetch_pages "repos/$UPSTREAM_REPO/releases?per_page=100" "$META/releases.json"
  fetch_pages "repos/$UPSTREAM_REPO/tags?per_page=100" "$META/tags.json"
  fetch_pages "repos/$UPSTREAM_REPO/branches?per_page=100" "$META/branches.json"
  fetch_pages "repos/$UPSTREAM_REPO/contributors?per_page=100" "$META/contributors.json" || true
  fetch_pages "repos/$UPSTREAM_REPO/issues?state=all&per_page=100&sort=created&direction=asc" "$META/issues.json"
  fetch_pages "repos/$UPSTREAM_REPO/pulls?state=all&per_page=100&sort=created&direction=asc" "$META/pulls.json"
  git ls-remote "https://github.com/$UPSTREAM_REPO" > "$META/upstream-refs.txt"
  git --git-dir="$GITDIR" log --all --date=iso-strict --format='%H%x09%ad%x09%an%x09%s' > "$META/commits.tsv"
  git --git-dir="$GITDIR" log master --reverse --date=short --format='%h %ad %an %s' > "$META/commit-log.txt"

  # issue 评论（含 PR 时间线评论，PR 在 API 上属于 issue）
  local nums
  nums=$(jq -r '.[].number' "$META/issues.json" | sort -n)
  echo "$nums" | xargs -r -P 6 -I{} bash -c \
    'gh api "repos/'"$UPSTREAM_REPO"'/issues/{}/comments?per_page=100" --paginate > "'"$META"'/issue-comments/{}.json" || true'
  local prnums
  prnums=$(jq -r '.[].number' "$META/pulls.json" | sort -n)
  echo "$prnums" | xargs -r -P 6 -I{} bash -c \
    'gh api "repos/'"$UPSTREAM_REPO"'/pulls/{}/reviews?per_page=100" --paginate > "'"$META"'/pull-reviews/{}.json" || true'
  echo "issues=$(jq 'length' "$META/issues.json") pulls=$(jq 'length' "$META/pulls.json") comment-files=$(ls "$META/issue-comments" | wc -l)"

  # wiki：上游 wiki 已启用但没有任何页面（.wiki.git 返回 Repository not found），如实记录
  if git clone --mirror "https://github.com/$UPSTREAM_REPO.wiki.git" "$WORK/wiki.git" 2>/dev/null; then
    echo "wiki 已镜像"
  else
    printf '上游 wiki 仓库不存在或为空（https://github.com/%s.wiki.git -> Repository not found），无可迁移页面。\n' \
      "$UPSTREAM_REPO" > "$META/WIKI-STATUS.txt"
  fi
}

stage_docs() {
  log "docs: 在镜像主分支追加说明（纯新增文件，不改动上游任何文件）"
  [ -d "$SRC" ] || git clone "$GITDIR" "$SRC"
  cd "$SRC"
  if git remote get-url origin >/dev/null 2>&1; then
    git remote set-url origin "$ORIGIN_URL"
  else
    git remote add origin "$ORIGIN_URL"
  fi
  git fetch origin >/dev/null 2>&1 || true
  git checkout -q master
  git reset --hard -q origin/master 2>/dev/null || true
  mkdir -p mirror
  cp -f "$SCRIPT_DIR/sync-mtproxy-mirror.sh" mirror/sync-mtproxy-mirror.sh
  chmod +x mirror/sync-mtproxy-mirror.sh
  cp -f "$SCRIPT_DIR/fetch-required-files.sh" mirror/fetch-required-files.sh
  chmod +x mirror/fetch-required-files.sh
  cp -f "$SCRIPT_DIR/MIRROR.md" MIRROR.md
  git add MIRROR.md mirror/sync-mtproxy-mirror.sh mirror/fetch-required-files.sh
  if git diff --cached --quiet; then
    echo "文档已是最新，无需提交"
  else
    git -c user.name="Xihuan520" -c user.email="624015796@qq.com" \
      commit -q -m "docs(mirror): 补充镜像说明与同步脚本（仅新增，不改上游文件）

上游: https://github.com/$UPSTREAM_REPO
说明见 MIRROR.md；同步脚本 mirror/sync-mtproxy-mirror.sh 幂等可重跑。"
    git push origin master
  fi
}

stage_archive() {
  log "archive: 离线归档（全量引用 + 元数据 + 构建产物 + 运行所需文件）"
  mkdir -p "$DIST"
  # 1) 裸仓库全量打包（含 refs/pull/*，可原地恢复）
  tar -C "$WORK" -czf "$DIST/MTProxy-git-full-$STAMP.tar.gz" mtproxy.git
  # 2) git bundle（含全部引用）
  local allrefs
  allrefs=$(git --git-dir="$GITDIR" for-each-ref --format='%(refname)')
  git --git-dir="$GITDIR" bundle create "$DIST/MTProxy-full-$STAMP.bundle" $allrefs >/dev/null
  # 3) 元数据
  tar -C "$WORK" -czf "$DIST/MTProxy-meta-$STAMP.tar.gz" meta
  # 4) 源码快照（master）
  git --git-dir="$GITDIR" archive --format=tar.gz --prefix="MTProxy-$STAMP/" -o "$DIST/MTProxy-source-$STAMP.tar.gz" master
  # 5) 自编译二进制（上游 Release 无任何附件，这里补上可运行产物）
  if [ -x "$SRC/objs/bin/mtproto-proxy" ]; then
    cp "$SRC/objs/bin/mtproto-proxy" "$DIST/mtproto-proxy-linux-amd64-$STAMP"
  fi
  # 6) 运行所需官方文件（来自 core.telegram.org，非私人凭证）
  curl -fsSL https://core.telegram.org/getProxySecret -o "$DIST/proxy-secret" || true
  curl -fsSL https://core.telegram.org/getProxyConfig -o "$DIST/proxy-multi.conf" || true
  # 7) 校验
  ( cd "$DIST" && sha256sum ./* > SHA256SUMS.txt )
  ls -lh "$DIST"
}

stage_release() {
  log "release: 创建/更新 Release 并上传附件（--clobber 覆盖同名，绝不删除已有资产）"
  cd "$DIST"
  local tag="v1"
  if ! gh release view "$tag" --repo "$OWNER/$REPO" >/dev/null 2>&1; then
    gh release create "$tag" --repo "$OWNER/$REPO" --verify-tag \
      --title "MTProxy v1 · 完整离线镜像与自编译产物（$STAMP）" \
      --notes-file "$SCRIPT_DIR/RELEASE-NOTES.md"
  else
    gh release edit "$tag" --repo "$OWNER/$REPO" --notes-file "$SCRIPT_DIR/RELEASE-NOTES.md"
  fi
  gh release upload "$tag" --repo "$OWNER/$REPO" --clobber ./*
}

stage_verify() {
  log "verify: 校验镜像完整性（引用数、提交数、文件哈希、Release 资产）"
  cd "$WORK"
  echo "上游 heads: $(git --git-dir="$GITDIR" for-each-ref refs/heads | wc -l) / 远端 heads: $(git ls-remote --heads origin | wc -l)"
  echo "上游 tags : $(git --git-dir="$GITDIR" for-each-ref refs/tags | wc -l) / 远端 tags : $(git ls-remote --tags origin | wc -l)"
  echo "上游 pull : $(git --git-dir="$GITDIR" for-each-ref refs/pull | wc -l) / 远端 pr/* : $(git ls-remote --heads origin 'pr/*' | wc -l)"
  echo "提交数    : $(git --git-dir="$GITDIR" rev-list --count master)"
  echo "远端 master: $(git ls-remote origin refs/heads/master | cut -f1)"
  echo "仓库文件数: $(gh api "repos/$OWNER/$REPO/git/trees/master?recursive=1" --jq '[.tree[]|select(.type=="blob")]|length')"
  gh release view v1 --repo "$OWNER/$REPO" --json tagName,assets --jq '"资产: "+([.assets[]|.name+"("+(.size|tostring)+"B)"]|join(", "))'
}

run_stage fetch   && stage_fetch
run_stage push    && stage_push
run_stage meta    && stage_meta
run_stage docs    && stage_docs
run_stage archive && stage_archive
run_stage release && stage_release
run_stage verify  && stage_verify
log "完成：https://github.com/$OWNER/$REPO"
