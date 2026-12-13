#!/usr/bin/env bash
# privacy-scan.sh — 隐私信息扫描。只读，不修改任何文件。
# 用法:
#   bash privacy-scan.sh [目录] [--staged|--all|--history]
#     --staged  (默认) 只扫暂存区新增行，提交前用
#     --all     扫全部已跟踪文件，定期体检用
#     --history 扫所有历史提交，开源前用（慢）
# 退出码: 0=无 FAIL  1=发现 FAIL
#
# 设计原则：
#   - 只读：本脚本绝不修改仓库，只输出诊断报告
#   - 只报告：修复动作由调用方（主 Agent）在用户确认后执行
#   - 不阻断：退出码 1 只是信号，主 Agent 可跳过
#   - 排除第三方代码（node_modules/vendor/min.js），否则误报爆炸
#   - 分级：FAIL=确定泄露  WARN=疑似，需人判断
#   - 行尾带 privacy-ok 注释的行跳过，用于豁免示例

set -uo pipefail

dir="."
mode="staged"
for arg in "$@"; do
  case "$arg" in
    --staged) mode="staged" ;;
    --all) mode="all" ;;
    --history) mode="history" ;;
    -*) echo "未知参数: $arg" >&2; exit 2 ;;
    *) dir="$arg" ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOCAL_CONFIG="$SCRIPT_DIR/../config.local.sh"
[ -f "$LOCAL_CONFIG" ] && . "$LOCAL_CONFIG"

PRIVATE_TERMS="${GIT_RELEASE_PRIVATE_TERMS:-}"
STRICT="${GIT_RELEASE_PRIVACY_STRICT:-}"
# 允许公开署名的文件（正则），默认 LICENSE* 与 AUTHORS*
ALLOW_FILES="${GIT_RELEASE_PRIVACY_ALLOW_FILES:-LICENSE|LICENSE\.|AUTHORS|COPYING}"

cd "$dir" 2>/dev/null || { echo "FAIL  目录不存在: $dir"; exit 1; }
git rev-parse --git-dir >/dev/null 2>&1 || { echo "FAIL  不是 git 仓库"; exit 1; }

FAILS=0
WARNS=0
pass() { printf '  \033[32m✓\033[0m %s\n' "$1"; }
warn() { printf '  \033[33m!\033[0m %s\n' "$1"; WARNS=$((WARNS+1)); }
fail() { printf '  \033[31m✗\033[0m %s\n' "$1"; FAILS=$((FAILS+1)); }

# 排除第三方与二进制
EXCLUDE_RE='(^|/)(node_modules|vendor|\.git|dist|build|target|\.venv|venv|__pycache__)/|\.min\.(js|css)$|\.(png|jpg|jpeg|gif|ico|svg|woff2?|ttf|eot|zip|gz|tgz|pdf|lock)$'

# 取待扫描内容
case "$mode" in
  staged)
    # 只取新增行，带文件名
    scan_input="$(git diff --cached -U0 2>/dev/null | awk '
      /^\+\+\+ b\// { f=substr($0,7); next }
      /^\+/ && !/^\+\+\+/ { print f ":" substr($0,2) }
    ' || true)"
    SCOPE="暂存区新增行"
    ;;
  all)
    # grep -Hn 自带「文件:行号:内容」，避免累计行号
    scan_input="$(git ls-files -z 2>/dev/null | grep -zvE "$EXCLUDE_RE" \
      | xargs -0 -r grep -HnE '.' 2>/dev/null || true)"
    SCOPE="全部已跟踪文件"
    ;;
  history)
    scan_input="$(git log --all -p --format='COMMIT %h' 2>/dev/null \
      | grep -E '^\+|^COMMIT ' | grep -v '^+++' || true)"
    SCOPE="全部历史提交"
    ;;
esac

# 过滤掉带 privacy-ok 豁免的行
scan_input="$(printf '%s\n' "$scan_input" | grep -v 'privacy-ok' || true)"

# 过滤掉豁免文件（如 LICENSE 的版权署名是合理公开的）
# 行格式: <file>:<line>:<content> 或 <file>:<content>（history 模式）
if [ -n "$ALLOW_FILES" ]; then
  scan_input="$(printf '%s\n' "$scan_input" | grep -vE "^(${ALLOW_FILES})(:|$)" || true)"
fi

echo "== 隐私扫描 =="
echo "目录: $(pwd)"
echo "范围: $SCOPE"
echo

if [ -z "$(printf '%s' "$scan_input" | tr -d '[:space:]')" ]; then
  pass "无可扫描内容"
  echo; printf '结果: \033[32m通过\033[0m\n'; exit 0
fi

show_hits() {
  printf '%s\n' "$1" | head -5 | sed 's/^/         /'
}

# 1. 配置里的个人账号/邮箱（精准匹配）—— FAIL
if [ -n "$PRIVATE_TERMS" ]; then
  hits=""
  for term in $PRIVATE_TERMS; do
    [ -z "$term" ] && continue
    h="$(printf '%s\n' "$scan_input" | grep -F "$term" || true)"
    [ -n "$h" ] && hits="${hits}${h}
"
  done
  hits="$(printf '%s' "$hits" | sed '/^[[:space:]]*$/d' | sort -u)"
  if [ -n "$hits" ]; then
    fail "含你的个人账号/邮箱（GIT_RELEASE_PRIVATE_TERMS）：
$(show_hits "$hits")"
  else
    pass "无个人账号/邮箱泄露"
  fi
else
  warn "未配置 GIT_RELEASE_PRIVATE_TERMS，跳过精准匹配"
fi

# 2. 密钥/token 形态 —— FAIL
secrets="$(printf '%s\n' "$scan_input" | grep -E \
  'gh[pousr]_[A-Za-z0-9]{16,}|github_pat_[A-Za-z0-9_]{20,}|sk-[A-Za-z0-9]{20,}|AKIA[0-9A-Z]{16}|-----BEGIN (RSA |EC |OPENSSH |PGP )?PRIVATE KEY-----|xox[baprs]-[A-Za-z0-9-]{10,}' \
  || true)"
if [ -n "$secrets" ]; then
  fail "发现疑似密钥/token：
$(show_hits "$secrets")"
else
  pass "无密钥/token"
fi

# 3. 通用个人信息 —— WARN（strict 模式下 FAIL）
# 邮箱：排除 SSH 地址（git@github.com）、noreply、示例域名
emails="$(printf '%s\n' "$scan_input" \
  | grep -E '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' \
  | grep -vE '(^|[^A-Za-z0-9._%+-])(git|ssh|hg|svn)@[A-Za-z0-9.-]+' \
  | grep -vE 'users\.noreply\.github\.com|noreply@|@example\.(com|org)|@test\.|you@example|你的邮箱|<[^>]*>' \
  || true)"
phones="$(printf '%s\n' "$scan_input" | grep -E '(^|[^0-9])1[3-9][0-9]{9}([^0-9]|$)' || true)"
private_ips="$(printf '%s\n' "$scan_input" \
  | grep -E '192\.168\.[0-9]{1,3}\.[0-9]{1,3}|(^|[^0-9])10\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}|172\.(1[6-9]|2[0-9]|3[01])\.[0-9]{1,3}\.[0-9]{1,3}' \
  || true)"

emit_personal() {
  local label="$1" hits="$2"
  [ -z "$hits" ] && return
  if [ -n "$STRICT" ]; then
    fail "$label：
$(show_hits "$hits")"
  else
    warn "$label（确认是否必要，可用 privacy-ok 豁免）：
$(show_hits "$hits")"
  fi
}
emit_personal "发现邮箱" "$emails"
emit_personal "发现手机号" "$phones"
emit_personal "发现内网 IP" "$private_ips"
[ -z "$emails$phones$private_ips" ] && pass "无通用个人信息（邮箱/手机号/内网IP）"

# 4. remote URL 含凭据 —— FAIL（只看当前配置，与扫描范围无关）
remote_url="$(git remote get-url origin 2>/dev/null || true)"
if printf '%s' "$remote_url" | grep -qE '://[^/]*:[^/]*@'; then
  fail "remote URL 含凭据（会写进 .git/config，分享仓库即泄露）：
         $remote_url
         改为: git remote set-url origin git@github.com:<user>/<repo>.git"
else
  pass "remote URL 无凭据"
fi

echo
if [ "$FAILS" -gt 0 ]; then
  printf '结果: \033[31m%d 项泄露\033[0m, %d 项待确认\n' "$FAILS" "$WARNS"
  echo
  echo "⚠ 本脚本只做诊断，未修改任何文件。"
  echo "  请把上述清单交给主 Agent 决定如何处理，可选："
  echo "    - 由主 Agent 修改代码/文档"
  echo "    - 移出暂存区（主 Agent 执行 git restore --staged <文件>）"
  echo "    - 确认无害后加 privacy-ok 豁免"
  echo "    - 用户要求跳过，直接提交（本检查不构成阻断）"
  exit 1
fi
printf '结果: \033[32m通过\033[0m（%d 项待确认）\n' "$WARNS"
exit 0
