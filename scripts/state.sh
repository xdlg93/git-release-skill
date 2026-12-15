#!/usr/bin/env bash
# state.sh — 打印仓库的「事实状态」。只读，不修改任何东西。
# 用法: bash state.sh [仓库目录，默认当前目录]
#
# 用途：发版前、汇报前，用实际读数代替记忆。
# 版本号、tag、提交、索引这些都会变，会话上文里的数字可能已过期。

set -uo pipefail

# 被 | head 之类的管道提前关闭时，安静退出，不刷 Broken pipe 报错
trap 'exit 0' PIPE

dir="${1:-.}"
cd "$dir" 2>/dev/null || { echo "目录不存在: $dir"; exit 1; }
git rev-parse --git-dir >/dev/null 2>&1 || { echo "不是 git 仓库: $(pwd)"; exit 1; }

echo "== 仓库事实状态 =="
echo "目录  : $(pwd)"
echo "分支  : $(git symbolic-ref --short HEAD 2>/dev/null || echo '(detached)')"

# 版本文件（多语言，读不到就明说）
ver=""
src=""
if [ -f package.json ]; then
  ver="$(node -e 'try{const p=JSON.parse(require("fs").readFileSync("package.json","utf8"));if(p.version)process.stdout.write(p.version)}catch(e){}' 2>/dev/null)"
  [ -n "$ver" ] && src="package.json"
fi
if [ -z "$ver" ] && [ -f pyproject.toml ]; then
  ver="$(grep -m1 -oE '^[[:space:]]*version[[:space:]]*=[[:space:]]*"[^"]+"' pyproject.toml 2>/dev/null | sed 's/.*"\(.*\)"/\1/')"
  [ -n "$ver" ] && src="pyproject.toml"
fi
if [ -z "$ver" ] && [ -f Cargo.toml ]; then
  ver="$(grep -m1 -oE '^[[:space:]]*version[[:space:]]*=[[:space:]]*"[^"]+"' Cargo.toml 2>/dev/null | sed 's/.*"\(.*\)"/\1/')"
  [ -n "$ver" ] && src="Cargo.toml"
fi
if [ -z "$ver" ] && [ -f VERSION ]; then
  ver="$(head -1 VERSION 2>/dev/null | tr -d '[:space:]v')"
  [ -n "$ver" ] && src="VERSION"
fi

if [ -n "$ver" ]; then
  echo "版本  : $ver  (来源: $src)"
else
  echo "版本  : (无版本文件，以 git tag 为准)"
fi

echo "HEAD  : $(git rev-parse --short HEAD 2>/dev/null) $(git log -1 --format=%s 2>/dev/null)"

# tag：总数 + 最近 5 个（按版本排序）+ 最高版本
tag_count="$(git tag | wc -l | tr -d ' ')"
if [ "$tag_count" -gt 0 ]; then
  echo "Tag   : 共 $tag_count 个，最高 $(git tag --sort=-version:refname | head -1)"
  echo "        最近: $(git tag --sort=-version:refname | head -5 | tr '\n' ' ')"
else
  echo "Tag   : 无（首次发版）"
fi

# 远端同步
remote_url="$(git remote get-url origin 2>/dev/null || true)"
if [ -z "$remote_url" ]; then
  echo "远端  : (未配置 origin)"
else
  branch="$(git symbolic-ref --short HEAD 2>/dev/null || echo '')"
  if [ -n "$branch" ] && git rev-parse --verify "origin/$branch" >/dev/null 2>&1; then
    ahead="$(git rev-list --count "origin/$branch..HEAD" 2>/dev/null || echo 0)"
    behind="$(git rev-list --count "HEAD..origin/$branch" 2>/dev/null || echo 0)"
    echo "远端  : $remote_url  (领先 $ahead / 落后 $behind)"
  else
    echo "远端  : $remote_url  (远端还没有 $branch 分支)"
  fi
fi

# 工作区
if git diff --quiet && git diff --cached --quiet; then
  echo "工作区: 干净"
else
  echo "工作区: $(git status --porcelain | wc -l | tr -d ' ') 项改动"
fi

# 市场索引（若存在）
if [ -f docs/index.json ]; then
  idx="$(node -e '
    try {
      const j = JSON.parse(require("fs").readFileSync("docs/index.json","utf8"));
      const v = (j.plugins && j.plugins[0] && j.plugins[0].versions) || [];
      if (!v.length) { console.log("(无版本条目)"); process.exit(0) }
      const top = v[0];
      console.log(top.version + " @ " + (top.source && top.source.commit ? top.source.commit.slice(0,7) : "?"));
    } catch (e) { console.log("(解析失败)") }
  ' 2>/dev/null)"
  echo "索引  : docs/index.json 最新条目 $idx"
fi

echo
echo "提示：以上是当前实际读数。汇报时用这里的值，不要沿用会话上文里的旧数字。"
