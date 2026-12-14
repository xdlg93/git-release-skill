#!/usr/bin/env bash
# preflight.sh — git 提交前只读体检。不修改仓库，只输出报告与退出码。
# 用法: bash preflight.sh [仓库目录，默认当前目录]
# 退出码: 0=全部通过或仅警告  1=存在 FAIL，必须先处理

set -uo pipefail

dir="${1:-.}"

# 加载本地配置（可选）。未创建则全部使用默认值。
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOCAL_CONFIG="$SCRIPT_DIR/../config.local.sh"
[ -f "$LOCAL_CONFIG" ] && . "$LOCAL_CONFIG"

WORKSPACE_ROOT="${GIT_RELEASE_WORKSPACE:-$HOME/work}"
LEGACY_PATHS="${GIT_RELEASE_LEGACY_PATHS:-}"
GIT_IDENTITY_NAME="${GIT_RELEASE_USER_NAME:-}"
GIT_IDENTITY_EMAIL="${GIT_RELEASE_USER_EMAIL:-}"

cd "$dir" 2>/dev/null || { echo "FAIL  目录不存在: $dir"; exit 1; }

FAILS=0
WARNS=0
pass() { printf '  \033[32m✓\033[0m %s\n' "$1"; }
warn() { printf '  \033[33m!\033[0m %s\n' "$1"; WARNS=$((WARNS+1)); }
fail() { printf '  \033[31m✗\033[0m %s\n' "$1"; FAILS=$((FAILS+1)); }

echo "== git-release 体检 =="
echo "目录: $(pwd)"

# 1. 是否为 git 仓库
if ! git rev-parse --git-dir >/dev/null 2>&1; then
  fail "不是 git 仓库"
  echo; echo "结果: 1 项失败"; exit 1
fi
pass "是 git 仓库"

# 1b. 仓库位置：应在工作区里，不能在运行时目录（~/.dsh）中
repo_root="$(git rev-parse --show-toplevel 2>/dev/null)"
workspace_root="$WORKSPACE_ROOT"
runtime_root="$HOME/.dsh"
case "$repo_root" in
  "$runtime_root"|"$runtime_root"/*)
    fail "仓库建在运行时目录里：$repo_root
         约定：仓库一律放在工作区 $workspace_root/<仓库名>/
         ~/.dsh/skills/ 只放「已安装的技能」，不放 .git。
         迁移：mv \"$repo_root\" $workspace_root/<仓库名>/"
    ;;
  "$workspace_root"|"$workspace_root"/*)
    pass "仓库位置合规（工作区内）"
    ;;
  *)
    warn "仓库不在标准工作区（$workspace_root）内：$repo_root"
    ;;
esac

# 2. 当前分支（不硬编码 main/master）
branch="$(git symbolic-ref --short HEAD 2>/dev/null || echo '')"
if [ -z "$branch" ]; then
  fail "处于分离头指针状态（detached HEAD），提交会丢。先 git switch 到分支"
else
  pass "当前分支: $branch"
  # 仅提示，不判失败：历史仓库 main/master 混用是已知现状
  if [ "$branch" != "main" ]; then
    warn "分支是 $branch（约定新仓库统一用 main；历史仓库保持原样）"
  fi
fi

# 3. git 身份
name="$(git config user.name 2>/dev/null || true)"
email="$(git config user.email 2>/dev/null || true)"
if [ -z "$name" ] || [ -z "$email" ]; then
  if [ -n "$GIT_IDENTITY_NAME" ] && [ -n "$GIT_IDENTITY_EMAIL" ]; then
    fail "git 身份未配置（会报 empty ident name）。执行：
         git config --local user.name \"$GIT_IDENTITY_NAME\"
         git config --local user.email \"$GIT_IDENTITY_EMAIL\"
       （建议只配 --local，不要用 --global）"
  else
    fail "git 身份未配置（会报 empty ident name）。执行：
         git config --local user.name \"你的名字\"
         git config --local user.email \"你的邮箱\"
       （可在 config.local.sh 里设 GIT_RELEASE_USER_NAME / GIT_RELEASE_USER_EMAIL 自动带出）"
  fi
else
  pass "身份: $name <$email>"
fi

# 4. 远端地址必须 SSH
remote_url="$(git remote get-url origin 2>/dev/null || true)"
if [ -z "$remote_url" ]; then
  warn "没有 origin 远端（新仓库首次推送前属正常）"
elif printf '%s' "$remote_url" | grep -qE '^https?://'; then
  fail "origin 用的是 HTTPS，本机走不通（会 Recv failure / 443 超时）。
         改为: git remote set-url origin git@github.com:<user>/<repo>.git"
else
  pass "origin: $remote_url"
fi

# 5. 工作区状态
if git diff --quiet && git diff --cached --quiet && [ -z "$(git ls-files --others --exclude-standard)" ]; then
  pass "工作区干净"
else
  changed=$(git status --porcelain | wc -l)
  warn "工作区有 $changed 项改动/未跟踪文件 —— 用 git status --short 看清再决定，切勿 checkout/reset --hard"
fi

# 6. 未解决的冲突标记
conflicts=$(git diff --name-only --diff-filter=U 2>/dev/null | wc -l)
if [ "$conflicts" -gt 0 ]; then
  fail "存在 $conflicts 个未解决冲突的文件"
else
  pass "无未解决冲突"
fi

# 7. 暂存区里是否混入敏感文件
staged="$(git diff --cached --name-only 2>/dev/null || true)"
if [ -n "$staged" ]; then
  risky=$(printf '%s\n' "$staged" | grep -Ei '(^|/)(\.env(\..*)?|.*\.pem|.*\.key|id_rsa|id_ed25519|.*credentials.*)$' || true)
  if [ -n "$risky" ]; then
    fail "暂存区疑似含敏感文件，请移出：
$(printf '%s\n' "$risky" | sed 's/^/         /')"
  else
    pass "暂存区无敏感文件"
  fi

  # 7b. 暂存区是否混入开发产物（截图 / 日志 / 临时脚本 / 依赖）
  #     这些不是源码，不该进版本库。图标目录与 docs/pkg 除外。
  artifacts=$(printf '%s\n' "$staged" \
    | grep -Ev '(^|/)(docs/icons|docs/pkg)/' \
    | grep -Ei '\.(png|jpg|jpeg|gif|webp|bmp|ico)$|\.(log|log\.[0-9]+)$|(^|/)(node_modules|coverage|test-results|playwright-report|dist|build)/|(^|/)(tmp|temp|scratch|debug|dump)[-_].*|(^|/).*\.(tmp|bak|orig|rej)$' \
    || true)
  if [ -n "$artifacts" ]; then
    fail "暂存区混入开发产物（非源码），请移出：
$(printf '%s\n' "$artifacts" | sed 's/^/         /')
         撤出：git restore --staged <文件>
         建议：把这类文件加进 .gitignore（模板见 templates/standard.gitignore）"
  else
    pass "暂存区无开发产物（截图/日志/临时脚本）"
  fi

  # 8. 暂存区是否含已废弃的旧路径（由 GIT_RELEASE_LEGACY_PATHS 配置，留空则跳过）
  #    只拦「真实使用」：排除 markdown 反引号内的规则描述与纯文档行。
  if [ -z "$LEGACY_PATHS" ]; then
    pass "未配置旧路径检查（GIT_RELEASE_LEGACY_PATHS 为空，跳过）"
  else
    legacy_hits=""
    for lp in $LEGACY_PATHS; do
      [ -z "$lp" ] && continue
      hits="$(git diff --cached -U0 2>/dev/null \
        | grep '^+' | grep -v '^+++' \
        | sed 's/^+//' \
        | grep -nF "$lp/" \
        | grep -vE '^[0-9]+:\s*(\||>|-|#|//)' \
        | grep -vF "\`$lp" \
        | grep -E "${lp}/[A-Za-z0-9._-]+" \
        || true)"
      [ -n "$hits" ] && legacy_hits="${legacy_hits}${hits}
"
    done
    legacy_hits="$(printf '%s' "$legacy_hits" | sed '/^[[:space:]]*$/d')"
    if [ -n "$legacy_hits" ]; then
      fail "暂存内容含旧路径（$LEGACY_PATHS）的实际使用。先改成 \$HOME 或当前路径再提交：
$(printf '%s\n' "$legacy_hits" | head -5 | sed 's/^/         /')"
    else
      pass "暂存区无旧路径的实际使用（$LEGACY_PATHS）"
    fi
  fi

  # 8b. 仓库根目录是否散落产物（未暂存也提醒，避免下次 add 时误入）
  #     只查仓库根，不递归；图标类与常规源码文件除外
  stray=$(ls -p 2>/dev/null | grep -v '/' | grep -Ei \
    '\.(png|jpg|jpeg|gif|webp|bmp|ico|log|tmp|bak|orig|rej)$|^(tmp|temp|scratch|debug|dump)[-_].*' \
    || true)
  if [ -n "$stray" ]; then
    warn "仓库根目录有非源码文件（未暂存，但下次 git add 易误入）：
$(printf '%s\n' "$stray" | sed 's/^/         /')
         建议移到工作区 _scratch/ 或 <项目>-archive/，或加进 .gitignore"
  else
    pass "仓库根目录无散落产物"
  fi

  # 9. 是否暂存了依赖 / 构建产物（覆盖多种语言）
  junk=$(printf '%s\n' "$staged" | grep -E \
    '(^|/)(node_modules|dist|build|out|target|coverage|vendor|\.venv|venv|__pycache__|\.pytest_cache|\.mypy_cache|\.npm)(/|$)' \
    || true)
  # 编译产物文件（按扩展名）
  junk_files=$(printf '%s\n' "$staged" | grep -E '\.(pyc|pyo|o|so|a|dll|exe|class|jar|wasm)$' || true)
  junk="${junk}${junk_files:+$'\n'$junk_files}"
  junk="$(printf '%s\n' "$junk" | sed '/^[[:space:]]*$/d' | sort -u)"
  if [ -n "$junk" ]; then
    fail "暂存区含依赖/构建产物，请移出：$(printf '%s' "$junk" | tr '\n' ' ')"
  else
    pass "暂存区无依赖/构建产物"
  fi
else
  warn "暂存区为空（还没 git add 任何文件）"
fi

# 10. 已跟踪文件里是否存在 .env 之类（历史遗留）
tracked_secrets=$(git ls-files 2>/dev/null | grep -Ei '(^|/)\.env(\..*)?$' || true)
if [ -n "$tracked_secrets" ]; then
  warn "以下敏感文件已被 git 跟踪（历史遗留，需人工处理）：
$(printf '%s\n' "$tracked_secrets" | sed 's/^/         /')"
fi

# 11. 与远端的同步状态（有 origin 才查）
if [ -n "$remote_url" ] && [ -n "$branch" ]; then
  if git rev-parse --verify "origin/$branch" >/dev/null 2>&1; then
    ahead=$(git rev-list --count "origin/$branch..HEAD" 2>/dev/null || echo 0)
    behind=$(git rev-list --count "HEAD..origin/$branch" 2>/dev/null || echo 0)
    if [ "$behind" -gt 0 ]; then
      warn "落后远端 $behind 个提交（推送可能被拒，届时停下问用户，不要 force）"
    fi
    [ "$ahead" -gt 0 ] && pass "领先远端 $ahead 个提交待推送"
    [ "$ahead" -eq 0 ] && [ "$behind" -eq 0 ] && pass "与远端 $branch 同步"
  else
    warn "远端还没有分支 $branch（首次推送前属正常）"
  fi
fi

# 10. 隐私信息（调用 privacy-scan.sh，只统计 FAIL 级）
if [ -x "$SCRIPT_DIR/privacy-scan.sh" ] && [ -n "$staged" ]; then
  if privacy_out="$(bash "$SCRIPT_DIR/privacy-scan.sh" . --staged 2>&1)"; then
    pass "隐私扫描通过"
  else
    fail "隐私扫描发现泄露：
$(printf '%s\n' "$privacy_out" | grep -E '^  \x1b\[31m|^         ' | head -8 | sed 's/^  /       /')"
  fi
fi

echo
if [ "$FAILS" -gt 0 ]; then
  printf '结果: \033[31m%d 项失败\033[0m, %d 项警告 —— 先处理失败项再提交\n' "$FAILS" "$WARNS"
  exit 1
fi
printf '结果: \033[32m全部通过\033[0m（%d 项警告）\n' "$WARNS"
exit 0
