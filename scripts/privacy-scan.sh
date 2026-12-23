#!/usr/bin/env bash
# privacy-scan.sh — 隐私信息扫描。只读，不修改任何文件。
# 用法:
#   bash privacy-scan.sh [目录] [--staged|--all|--history|--release] [vX.Y.Z]
#     --staged  (默认) 只扫暂存区新增行，提交前用
#     --all     扫全部已跟踪文件，定期体检用
#     --history 扫所有历史提交，开源前用（慢）
#     --release 只扫「对外发布的文本」：Release 正文 / CHANGELOG 段落 / tag 注释
#               额外拦截运营信息：服务商名、真实公网 IP、具体 key 文件名、真实域名
# 退出码: 0=无 FAIL  1=发现 FAIL
#
# 设计原则：
#   - 只读：本脚本绝不修改仓库，只输出诊断报告
#   - 只报告：修复动作由调用方 agent 在用户确认后执行
#   - 不阻断：退出码 1 只是信号，调用方 agent 可跳过
#   - 排除第三方代码（node_modules/vendor/min.js），否则误报爆炸
#   - 分级：FAIL=确定泄露  WARN=疑似，需人判断
#   - 行尾带 privacy-ok 注释的行跳过，用于豁免示例

set -uo pipefail

dir="."
mode="staged"
rel_ver=""
for arg in "$@"; do
  case "$arg" in
    --staged) mode="staged" ;;
    --all) mode="all" ;;
    --history) mode="history" ;;
    --release) mode="release" ;;
    -*) echo "未知参数: $arg" >&2; exit 2 ;;
    v[0-9]*) rel_ver="${arg#v}" ;;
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

# ── 发布说明模式（--release）──────────────────────────────────
# 只扫「对外发布的文本」，额外拦截运营信息。
# 起因：0.1.10 的 Release 正文写了「A real Vultr host was connected with
# id_ed25519_vultr」，暴露了服务商、真实主机验证方式、具体 key 文件名。
# 当时的 --staged 扫描只匹配账号/邮箱/token/密钥/内网 IP，全部漏过。
if [ "$mode" = "release" ]; then
  echo "== 发布说明隐私检查 =="
  echo "目录: $(pwd)"

  ver="$rel_ver"
  if [ -z "$ver" ] && [ -f package.json ]; then
    ver="$(node -e 'try{const p=JSON.parse(require("fs").readFileSync("package.json","utf8"));if(p.version)process.stdout.write(p.version)}catch(e){}' 2>/dev/null)"
  fi
  echo "版本: ${ver:-（未指定）}"

  rel_text=""
  scanned=""

  if [ -n "$ver" ] && [ -f "docs/releases/v${ver}.md" ]; then
    rel_text="${rel_text}
$(cat "docs/releases/v${ver}.md" 2>/dev/null)"
    scanned="${scanned} docs/releases/v${ver}.md"
  fi

  if [ -n "$ver" ] && [ -f CHANGELOG.md ]; then
    sec="$(awk -v v="$ver" '
      $0 ~ "^##[[:space:]]+"v"[[:space:]]*$" {f=1; next}
      f && /^##[[:space:]]/ {exit}
      f {print}
    ' CHANGELOG.md 2>/dev/null)"
    if [ -n "$sec" ]; then
      rel_text="${rel_text}
${sec}"
      scanned="${scanned} CHANGELOG.md#${ver}"
    fi
  fi

  if [ -n "$ver" ] && git rev-parse --verify "refs/tags/v${ver}" >/dev/null 2>&1; then
    ann="$(git tag -l --format='%(contents)' "v${ver}" 2>/dev/null || true)"
    if [ -n "$ann" ]; then
      rel_text="${rel_text}
${ann}"
      scanned="${scanned} tag:v${ver}"
    fi
  fi

  if [ -z "$(printf '%s' "$rel_text" | tr -d '[:space:]')" ]; then
    warn "没有找到发布说明内容（docs/releases / CHANGELOG / tag 注释都为空）"
    echo
    printf '结果: \033[32m通过\033[0m（0 项待确认）\n'
    exit 0
  fi
  echo "扫描:${scanned}"
  echo

  rel_text="$(printf '%s\n' "$rel_text" | grep -v 'privacy-ok' || true)"

  # R1. 服务商 / 云厂商名 —— FAIL
  vendors="$(printf '%s\n' "$rel_text" | grep -inE \
    '\b(vultr|digitalocean|digital ?ocean|linode|hetzner|upcloud|scaleway|ovh|contabo|racknerd|bandwagonhost|搬瓦工|lightsail|ec2|aliyun|阿里云|腾讯云|tencent ?cloud|azure|google ?cloud|oracle ?cloud|amazon web services)\b' \
    || true)"
  if [ -n "$vendors" ]; then
    fail "发布说明提到服务商/云厂商（暴露你在用哪家 VPS）：
$(printf '%s\n' "$vendors" | head -5 | sed 's/^/         /')
         改成中性说法（如「已在真实主机上验证」），或确有必要时加 privacy-ok"
  else
    pass "未提及服务商"
  fi

  # R2. 公网 IPv4 —— FAIL（内网/RFC5737 保留地址放行）
  pubips="$(printf '%s\n' "$rel_text" | grep -oE '\b([0-9]{1,3}\.){3}[0-9]{1,3}\b' \
    | grep -vE '^(127\.|10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.|0\.0\.0\.0|255\.|169\.254\.|192\.0\.2\.|198\.51\.100\.|203\.0\.113\.)' \
    | sort -u || true)"
  if [ -n "$pubips" ]; then
    fail "发布说明含公网 IP（真实主机地址）：
$(printf '%s\n' "$pubips" | head -5 | sed 's/^/         /')
         改用 192.0.2.x（RFC 5737 文档保留地址）"
  else
    pass "无公网 IP"
  fi

  # R3. 具体 key 文件名（带后缀）—— FAIL
  #     id_ed25519 本身是通用约定，放行；id_ed25519_vultr 这种带后缀的会暴露用途/环境
  keyfiles="$(printf '%s\n' "$rel_text" | grep -oE 'id_(rsa|ed25519|ecdsa|dsa)(_[A-Za-z0-9._-]+)' | sort -u || true)"
  if [ -n "$keyfiles" ]; then
    fail "发布说明含具体 key 文件名（暴露你的密钥命名习惯/环境）：
$(printf '%s\n' "$keyfiles" | head -5 | sed 's/^/         /')
         改用通用写法 id_ed25519 / id_rsa（不带厂商或环境后缀）
         厂商后缀暴露服务商，环境后缀（prod/test）暴露用途"
  else
    pass "无具体 key 文件名"
  fi

  # R4. 真实域名 —— WARN
  domains="$(printf '%s\n' "$rel_text" \
    | grep -oiE '\b[a-z0-9][a-z0-9.-]*\.(com|net|org|io|cn|top|xyz|dev|app|cloud|me|info|co|site|online)\b' \
    | grep -viE 'example\.(com|org|net)|github\.(com|io)|npmjs\.com|nodejs\.org|^localhost$' \
    | sort -u || true)"
  if [ -n "$domains" ]; then
    warn "发布说明含域名（确认是否必要）：
$(printf '%s\n' "$domains" | head -5 | sed 's/^/         /')
         示例请用 example.com，或加 privacy-ok 豁免"
  else
    pass "无额外域名"
  fi

  # R5. 具体设施 / 规模描述 —— WARN
  #     注意：中性说法「已在真实主机上验证」不算，只查具体设施与规模
  opsdesc="$(printf '%s\n' "$rel_text" \
    | grep -inE '生产环境|production environment|production server|live server|真实服务器|\b[0-9]+[[:space:]]*(台|nodes?|servers?)\b' \
    || true)"
  if [ -n "$opsdesc" ]; then
    warn "发布说明提到具体设施/规模（确认不暴露你的部署情况）：
$(printf '%s\n' "$opsdesc" | head -5 | sed 's/^/         /')"
  else
    pass "无具体设施/规模描述"
  fi

  echo
  if [ "$FAILS" -gt 0 ]; then
    printf '结果: \033[31m%d 项泄露\033[0m, %d 项待确认\n' "$FAILS" "$WARNS"
    echo
    echo "⚠ 本脚本只做诊断，未修改任何文件。发布说明请人工逐行复核后再发。"
    exit 1
  fi
  printf '结果: \033[32m通过\033[0m（%d 项待确认）\n' "$WARNS"
  echo
  echo "⚠ 自动扫描通过 ≠ 可以发布。发布前必须人工逐行读一遍："
  echo "   - Release 正文 / docs/releases/v${ver:-X.Y.Z}.md"
  echo "   - tag 注释（git tag -l --format='%(contents)' v${ver:-X.Y.Z}）"
  echo "   - CHANGELOG 该版本段落"
  exit 0
fi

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
  echo "  请把上述清单呈现给用户决定如何处理，可选："
  echo "    - 由 agent 修改代码/文档"
  echo "    - 移出暂存区（执行 git restore --staged <文件>）"
  echo "    - 确认无害后加 privacy-ok 豁免"
  echo "    - 用户要求跳过，直接提交（本检查不构成阻断）"
  exit 1
fi
printf '结果: \033[32m通过\033[0m（%d 项待确认）\n' "$WARNS"
exit 0
