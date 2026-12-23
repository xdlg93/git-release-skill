#!/usr/bin/env bash
# release-check.sh — 发版前只读校验。不修改仓库，只输出报告与退出码。
# 用法: bash release-check.sh <tag，例如 v0.5.7> [仓库目录，默认当前目录] [--type plugin|skill|general]
# 退出码: 0=可发版  1=存在阻断项

set -uo pipefail

tag=""
dir="."
force_type=""
for arg in "$@"; do
  case "$arg" in
    --type) force_type="__NEXT__" ;;
    *)
      if [ "$force_type" = "__NEXT__" ]; then
        force_type="$arg"
      elif [ -z "$tag" ]; then
        tag="$arg"
      else
        dir="$arg"
      fi
      ;;
  esac
done

if [ -z "$tag" ]; then
  echo "用法: bash release-check.sh <tag> [仓库目录] [--type plugin|skill|general]"
  echo "例:   bash release-check.sh v0.5.7"
  echo "      bash release-check.sh v1.2.3 . --type general"
  exit 1
fi

# 脚本自身目录（必须在 cd 之前算，否则 cd 后就找不到了）
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

cd "$dir" 2>/dev/null || { echo "FAIL  目录不存在: $dir"; exit 1; }

FAILS=0
WARNS=0
pass() { printf '  \033[32m✓\033[0m %s\n' "$1"; }
warn() { printf '  \033[33m!\033[0m %s\n' "$1"; WARNS=$((WARNS+1)); }
fail() { printf '  \033[31m✗\033[0m %s\n' "$1"; FAILS=$((FAILS+1)); }

echo "== git-release 发版校验 =="
echo "目录: $(pwd)"
echo "目标 tag: $tag"

version="${tag#v}"

# 0. 项目类型识别（排除法：插件 → 技能 → 普通代码项目）
detect_type() {
  # DSH 插件：有 cordis.patch.yml，或 package.json 里带 dsh 字段
  if [ -f cordis.patch.yml ]; then echo plugin; return; fi
  if [ -f package.json ] && node -e '
      const p = JSON.parse(require("fs").readFileSync("package.json","utf8"));
      process.exit(p && p.dsh ? 0 : 1);
    ' 2>/dev/null; then echo plugin; return; fi
  # 技能仓库：根目录有 SKILL.md
  if [ -f SKILL.md ]; then echo skill; return; fi
  # 其余都按普通代码项目处理
  echo general
}

if [ -n "$force_type" ] && [ "$force_type" != "__NEXT__" ]; then
  project_type="$force_type"
  pass "项目类型: $project_type（--type 指定）"
else
  project_type="$(detect_type)"
  case "$project_type" in
    plugin)  pass "项目类型: DSH 插件（检测到 cordis.patch.yml 或 package.json 的 dsh 字段）" ;;
    skill)   pass "项目类型: 技能仓库（检测到 SKILL.md）" ;;
    general) pass "项目类型: 普通代码项目（非插件、非技能）" ;;
  esac
fi

# 0a. 插件标识完整性：像插件却没标识，会被误判为普通项目
#     误判后果：跳过市场索引 / Pages / Release 工作流等全部插件专属检查，
#     发版流程会静默走错分支。
# 用户显式指定类型时尊重其判断，不做自动推断告警
if [ -n "$force_type" ] && [ "$force_type" != "__NEXT__" ]; then
  :  # 已显式指定，跳过
elif [ "$project_type" != "plugin" ]; then
  looks_like_plugin=""
  [ -f docs/index.json ] && looks_like_plugin="docs/index.json（市场索引）"
  if [ -z "$looks_like_plugin" ] && [ -f package.json ] && node -e '
      const fs = require("fs");
      try {
        const p = JSON.parse(fs.readFileSync("package.json","utf8"));
        const kws = Array.isArray(p.keywords) ? p.keywords : [];
        process.exit(kws.includes("dsh-plugin") ? 0 : 1);
      } catch (e) { process.exit(1); }
    ' 2>/dev/null; then
    looks_like_plugin="package.json 的 keywords 含 dsh-plugin"
  fi
  if [ -z "$looks_like_plugin" ] && [ -f package.json ] && node -e '
      const fs = require("fs");
      try {
        const p = JSON.parse(fs.readFileSync("package.json","utf8"));
        const d = p.dependencies || {}, pd = p.peerDependencies || {};
        process.exit((d["@deepseek-ai/schemastery"] || pd["@deepseek-ai/schemastery"]) ? 0 : 1);
      } catch (e) { process.exit(1); }
    ' 2>/dev/null; then
    looks_like_plugin="依赖 @deepseek-ai/schemastery"
  fi

  if [ -n "$looks_like_plugin" ]; then
    fail "疑似 DSH 插件但缺少插件标识：检测到 $looks_like_plugin，
         但既没有 cordis.patch.yml，package.json 也没有 dsh 字段。
         这会被当成普通项目，跳过市场索引 / Pages / Release 等插件检查。
         修复：二选一 ——
           a) 补 cordis.patch.yml
           b) 在 package.json 加 \"dsh\": { \"bundle\": { \"patch\": \"./cordis.patch.yml\" } }
         若确实不是插件，请显式指定: --type general"
  fi
fi

# 0b. 读取版本号（多语言，读不到不报错）
read_version() {
  # Node
  if [ -f package.json ]; then
    local v
    v="$(node -e '
      try {
        const p = JSON.parse(require("fs").readFileSync("package.json","utf8"));
        if (typeof p.version === "string" && p.version.trim()) process.stdout.write(p.version.trim());
      } catch (e) {}
    ' 2>/dev/null)"
    if [ -n "$v" ]; then echo "$v"; return; fi
  fi
  # Python: pyproject.toml 的 version = "x.y.z"
  if [ -f pyproject.toml ]; then
    local v
    v="$(grep -m1 -oE '^[[:space:]]*version[[:space:]]*=[[:space:]]*"[^"]+"' pyproject.toml 2>/dev/null | sed 's/.*"\(.*\)"/\1/')"
    if [ -n "$v" ]; then echo "$v"; return; fi
  fi
  # Rust: Cargo.toml
  if [ -f Cargo.toml ]; then
    local v
    v="$(grep -m1 -oE '^[[:space:]]*version[[:space:]]*=[[:space:]]*"[^"]+"' Cargo.toml 2>/dev/null | sed 's/.*"\(.*\)"/\1/')"
    if [ -n "$v" ]; then echo "$v"; return; fi
  fi
  # 通用 VERSION 文件
  if [ -f VERSION ]; then
    head -1 VERSION 2>/dev/null | tr -d '[:space:]v'
    return
  fi
}

project_version="$(read_version)"

# 1. tag 格式
if ! printf '%s' "$tag" | grep -qE '^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$'; then
  fail "tag 格式不合规：$tag（应为 vX.Y.Z）"
else
  pass "tag 格式合规"
fi

# 2. 版本号与 tag 一致（按类型决定严格程度）
if [ "$project_type" = "general" ]; then
  # 普通项目：能读到版本就校验，读不到以 tag 为准，不报错
  if [ -z "$project_version" ]; then
    warn "未找到版本文件（package.json/pyproject.toml/Cargo.toml/VERSION），以 git tag 为版本依据"
  elif [ "$project_version" != "$version" ]; then
    fail "版本不一致：版本文件=$project_version，tag 要求 $version"
  else
    pass "版本文件版本 = $version"
  fi
elif [ ! -f package.json ]; then
  # 技能仓库常常没有 package.json（如 git-release-skill），不强制
  if [ "$project_type" = "skill" ]; then
    if [ -n "$project_version" ]; then
      [ "$project_version" = "$version" ] && pass "版本文件版本 = $version" \
        || fail "版本不一致：版本文件=$project_version，tag 要求 $version"
    else
      warn "技能仓库无 package.json，以 git tag 为版本依据"
    fi
  else
    fail "没有 package.json（$project_type 类型必须有）"
  fi
else
  # 用 JSON.parse 显式读取，区分「JSON 坏了」与「版本不一致」
  if ! pkgver="$(node -e '
    const fs = require("fs");
    try {
      const p = JSON.parse(fs.readFileSync("package.json", "utf8"));
      if (typeof p.version !== "string" || p.version.trim() === "") {
        console.error("NO_VERSION"); process.exit(2);
      }
      process.stdout.write(p.version.trim());
    } catch (e) { console.error("BAD_JSON"); process.exit(3); }
  ' 2>/tmp/.rc_err)"; then
    reason="$(cat /tmp/.rc_err 2>/dev/null)"
    if [ "$reason" = "BAD_JSON" ]; then
      fail "package.json 不是合法 JSON，无法读出版本号"
    else
      fail "package.json 缺少 version 字段"
    fi
    pkgver="<无法读取>"
  fi
  rm -f /tmp/.rc_err
  if [ "$pkgver" = "<无法读取>" ]; then
    :  # 上面已报错
  elif [ "$pkgver" != "$version" ]; then
    fail "版本不一致：package.json=$pkgver，tag 要求 $version。先改 package.json"
  else
    pass "package.json 版本 = $version"
  fi
fi

# 3. CHANGELOG 有对应段落（普通项目可选，只提醒）
if [ "$project_type" = "general" ]; then
  if [ -f CHANGELOG.md ] && ! grep -qE "^##[[:space:]]+${version}[[:space:]]*$" CHANGELOG.md; then
    warn "有 CHANGELOG.md 但缺少 '## $version' 段落"
  fi
elif [ ! -f CHANGELOG.md ]; then
  [ "$project_type" = "skill" ] || warn "没有 CHANGELOG.md（Release 正文可能为空）"
elif ! grep -qE "^##[[:space:]]+${version}[[:space:]]*$" CHANGELOG.md; then
  fail "CHANGELOG.md 缺少 '## $version' 段落（Release 正文会提取失败）"
else
  pass "CHANGELOG.md 有 $version 段落"
  body="$(awk -v v="$version" '
    $0 ~ "^##[[:space:]]+"v"[[:space:]]*$" {f=1; next}
    f && /^##[[:space:]]/ {exit}
    f {print}
  ' CHANGELOG.md | sed '/^[[:space:]]*$/d')"
  if [ -z "$body" ]; then
    fail "CHANGELOG.md 的 $version 段落是空的"
  else
    pass "CHANGELOG 段落有内容（$(printf '%s\n' "$body" | wc -l) 行）"
  fi
fi

# 3b. 发布说明隐私（对外文本会公开在 Release / tag / CHANGELOG）
#     起因：0.1.10 的 Release 正文写了服务商名、真实主机 IP、具体 key 文件名。
#     常规 privacy-scan 只扫代码里的账号/密钥，扫不到这类运营信息。
if [ -x "$SCRIPT_DIR/privacy-scan.sh" ]; then
  if rel_out="$(bash "$SCRIPT_DIR/privacy-scan.sh" . --release "$tag" 2>&1)"; then
    pass "发布说明隐私检查通过（仍需人工逐行复核）"
  else
    fail "发布说明含隐私泄露，修好再发：
$(printf '%s\n' "$rel_out" | grep -E '^  \x1b\[31m|^         ' | head -12 | sed 's/^  /       /')"
  fi
else
  warn "未找到 privacy-scan.sh，跳过发布说明隐私检查"
fi

# 4. tag 是否已存在（本地/远端）
if git rev-parse --verify "refs/tags/$tag" >/dev/null 2>&1; then
  fail "本地已存在 tag $tag —— 换新版本号，不要 -f 覆盖"
else
  pass "本地无同名 tag"
fi
if remote_url="$(git remote get-url origin 2>/dev/null)"; then
  remote_tags="$(timeout 20 git ls-remote --tags origin "refs/tags/$tag" 2>/dev/null || true)"
  if [ -n "$remote_tags" ]; then
    fail "远端已存在 tag $tag —— 换新版本号"
  else
    pass "远端无同名 tag（或查询未命中）"
  fi
fi

# 4b. 版本号不得倒退（新版本必须大于当前最高 tag）
if latest="$(git tag --list 'v*' --sort=-version:refname 2>/dev/null | head -1)" && [ -n "$latest" ]; then
  latest_ver="${latest#v}"
  # 用 sort -V 比较：若 latest_ver >= version，说明没升版本或倒退了
  if [ "$latest_ver" != "$version" ]; then
    greater="$(printf '%s\n%s\n' "$latest_ver" "$version" | sort -V | tail -1)"
    if [ "$greater" = "$latest_ver" ]; then
      fail "版本号未递增：当前最高是 $latest（$latest_ver），目标是 $version。新版本必须更大"
    else
      pass "版本号递增：$latest_ver → $version"
    fi
  fi
else
  warn "仓库还没有 v* tag（首次发版，跳过递增检查）"
fi

# 4c. tag 必须是注释 tag（禁止轻量 tag）
#     已存在的同名 tag 上面已拦；这里检查历史上是否有轻量 tag，提醒新发版用 -a
lightweight="$(git for-each-ref refs/tags --format='%(refname:short) %(objecttype)' 2>/dev/null \
  | awk '$2=="commit"{print $1}' | head -5)"
if [ -n "$lightweight" ]; then
  warn "发现轻量 tag（缺 -a）：$(printf '%s' "$lightweight" | tr '\n' ' ')
       新发版一律用注释 tag：git tag -a \"$tag\" -m \"...\""
else
  pass "历史 tag 均为注释 tag"
fi

# 5. 工作区必须干净（发版不允许带着未提交改动打 tag）
if git diff --quiet && git diff --cached --quiet; then
  pass "工作区干净（已跟踪文件无未提交改动）"
else
  fail "工作区有未提交改动 —— 先提交，否则 tag 指向的内容与本地不一致"
fi

# 6. 当前分支（自适应，不硬编码）
branch="$(git symbolic-ref --short HEAD 2>/dev/null || echo '')"
if [ -z "$branch" ]; then
  fail "detached HEAD，无法安全打 tag"
else
  pass "当前分支: $branch"
fi

# 7. 与远端同步
if [ -n "$branch" ] && git rev-parse --verify "origin/$branch" >/dev/null 2>&1; then
  ahead=$(git rev-list --count "origin/$branch..HEAD" 2>/dev/null || echo 0)
  behind=$(git rev-list --count "HEAD..origin/$branch" 2>/dev/null || echo 0)
  [ "$behind" -gt 0 ] && fail "落后远端 $behind 个提交，先 pull/rebase"
  [ "$ahead" -gt 0 ] && warn "领先远端 $ahead 个提交（记得先推代码，再单独推 tag）"
  [ "$ahead" -eq 0 ] && [ "$behind" -eq 0 ] && pass "与远端同步"
fi

# 8. Release 工作流存在性（tag 能否触发 Release 的前提）
#    普通代码项目不强制发 Release，缺工作流只提示
if [ "$project_type" = "general" ] && [ ! -f .github/workflows/release.yml ]; then
  warn "普通项目无 .github/workflows/release.yml（不发 GitHub Release，属正常）"
fi
if [ -f .github/workflows/release.yml ]; then
  pass "存在 .github/workflows/release.yml"
  if grep -qE "tags:|'v\*'|\"v\*\"" .github/workflows/release.yml; then
    pass "release.yml 监听 tag 推送"
  else
    fail "release.yml 没有监听 v* tag，推 tag 不会发 Release"
  fi
  # 关键坑：工作流必须已在默认分支上，否则首个 tag 不触发
  # 注意：不要写成 `git ls-tree ... | grep -q` —— grep -q 匹配到就退出，
  # 会让 git 收到 SIGPIPE 返回 141，在 pipefail 下整条管道被误判为失败。
  # 先取输出到变量再判断，规避这个问题。
  if remote_url="$(git remote get-url origin 2>/dev/null)"; then
    remote_files="$(git ls-tree -r --name-only "origin/$branch" 2>/dev/null || true)"
    if printf '%s\n' "$remote_files" | grep -qx '.github/workflows/release.yml'; then
      pass "release.yml 已在远端默认分支上"
    else
      fail "release.yml 还没在远端 $branch 上 —— 必须先推代码，确认工作流落地后再单独推 tag"
    fi
  fi
elif [ "$project_type" = "plugin" ]; then
  warn "没有 .github/workflows/release.yml（本仓库不发 GitHub Release？）"
fi

# 9. 市场索引（仅 DSH 插件使用）
if [ "$project_type" = "general" ]; then
  :  # 普通项目无市场索引概念，跳过
elif [ -f scripts/publish-market-index.mjs ]; then
  pass "有市场索引脚本 scripts/publish-market-index.mjs"
  if [ -f scripts/verify-index-digests.mjs ]; then
    pass "有索引校验脚本 scripts/verify-index-digests.mjs（发版后记得跑）"
  else
    warn "没有 verify-index-digests.mjs，索引 tgz 校验需人工确认"
  fi
elif [ -f docs/index.json ]; then
  warn "有 docs/index.json 但没有生成脚本，确认索引是否需手工更新"
else
  pass "不使用市场索引（跳过）"
fi

# 9b. 关键：tgz 安装包必须在打 tag 之前入库（B. notes 文件型）
#     原因：release.yml 从「tag 指向的提交」里找 tgz 挂到 Release。
#     若 tag 先打、tgz 后提交，Release 的 assets 会是空的，只能靠改 notes 补救。
if [ -f docs/releases ] || [ -d docs/releases ] || [ -d docs/pkg ]; then
  # 用「目标版本」拼包名，不能用 package.json 当前版本
  # （打 tag 前 package.json 可能已改，也可能还没改，两者都要对得上）
  pkg_name="$(node -e '
    try {
      const p = JSON.parse(require("fs").readFileSync("package.json","utf8"));
      process.stdout.write(p.name || "");
    } catch (e) { process.stdout.write(""); }
  ' 2>/dev/null)"
  if [ -n "$pkg_name" ]; then
    canonical="${pkg_name}-${version}.tgz"
  else
    canonical=""
  fi
  if [ -n "$canonical" ]; then
    tgz_path="docs/pkg/$canonical"
    # 已跟踪 = 会进入本次 tag 指向的提交
    if git ls-files --error-unmatch "$tgz_path" >/dev/null 2>&1; then
      pass "安装包已入库: $tgz_path"
      # 还要确认它确实在本次将要提交的内容里（无未提交改动）
      if ! git diff --quiet -- "$tgz_path" 2>/dev/null; then
        fail "安装包有未提交改动: $tgz_path —— 先提交，否则 tag 指向旧包"
      fi
    elif [ -f "$tgz_path" ]; then
      fail "安装包存在于磁盘但未入库: $tgz_path
         必须先 git add 并提交，再打 tag。
         否则 tag 指向的提交里没有 tgz，Release 的 assets 会是空的。"
    else
      fail "缺少本次版本的安装包: $tgz_path
         先运行打包脚本（如 node scripts/pack-release.mjs），提交后再打 tag。"
    fi
  fi
fi

# 10. 提醒：.tgz 是否被 ignore（会漏掉发版包）
if [ -f .gitignore ] && grep -qE '^\*\.tgz$' .gitignore; then
  pkg_files="$(git ls-files docs/pkg 2>/dev/null || true)"
  if printf '%s\n' "$pkg_files" | grep -q '\.tgz$'; then
    warn ".gitignore 含 *.tgz，但 docs/pkg 下有 tgz 被强制跟踪 —— 重新 add 时容易漏包，发版后核对 docs/pkg 文件数"
  fi
fi

# 11. 首次发版：提醒用户配 GitHub Pages（agent 无 token，做不了）
if [ "$project_type" = "general" ]; then
  :  # 普通项目不需要 Pages
elif [ -f docs/index.json ]; then
  if [ -z "$(git tag --list 'v*' 2>/dev/null)" ]; then
    warn "首次发版：Pages 必须由【用户】手动开启（agent 无 token，做不了）
         请用户执行：仓库 → Settings → Pages
           Source: Deploy from a branch
           Branch: ${branch:-<默认分支>}（让用户看仓库实际分支名，不要猜）
           Folder: /docs  →  Save
         ⚠ 等用户回复「已开好」后再验证，不要反复 curl 探测
         验证: curl -sL -o /dev/null -w '%{http_code}' https://<owner>.github.io/<repo>/index.json"
    [ -f docs/.nojekyll ] || fail "缺少 docs/.nojekyll —— Pages 会跑 Jekyll 改写文件名"
  fi
else
  # 没有市场索引的仓库（如 agent preset）不需要 Pages
  tracked_files="$(git ls-files 2>/dev/null || true)"
  if printf '%s\n' "$tracked_files" | grep -q '^presets/'; then
    pass "agent preset 仓库，不需要 Pages 与市场索引"
  fi
fi

echo
if [ "$FAILS" -gt 0 ]; then
  printf '结果: \033[31m%d 项阻断\033[0m, %d 项警告 —— 先处理阻断项再发版\n' "$FAILS" "$WARNS"
  exit 1
fi
printf '结果: \033[32m可以发版\033[0m（%d 项警告）\n' "$WARNS"
echo
if [ "$project_type" = "general" ]; then
  echo "发版顺序（普通代码项目）："
  echo "  1) git push origin $branch        # 推代码"
  echo "  2) git tag -a $tag -m \"...\"       # 注释 tag"
  echo "  3) git push origin $tag           # 单独推 tag"
  echo "  4) 需要 Release 才建；不需要就到此为止"
  echo
  echo "发版成功后汇报：提交 / 版本 / Tag / Tag commit（有 Release 再加一行）"
else
  echo "发版顺序提醒："
  echo "  1) git push origin $branch        # 先推代码"
  echo "  2) git push origin $tag           # 再单独推 tag（会触发 Release）"
  echo "  3) 等 Actions 跑完，确认 Release 已建出"
  echo "  4) 生成市场索引 → 校验 digest → 再提交索引"
  echo
  echo "发版成功后按固定格式汇报：提交 / 版本 / Tag / Tag commit / Release / 市场索引 / 安装包"
fi
exit 0
