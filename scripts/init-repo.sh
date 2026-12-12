#!/usr/bin/env bash
# init-repo.sh — 在本机工作区初始化一个新仓库骨架。会创建目录、写 .gitignore、首次提交。
# 用法: bash init-repo.sh <仓库名> [--lang python|node|rust|go|generic]
# 例:   bash init-repo.sh my-tool --lang python
#
# 做的事：
#   1. 在工作区下建目录（默认 $HOME/work，可用 config.local.sh 的 GIT_RELEASE_WORKSPACE 覆盖）
#   2. git init -b main
#   3. 配仓库内 local 身份（本机全局为空）
#   4. 按语言生成 .gitignore
#   5. 首次提交
#
# 不做：建远端、推代码（远端由用户手动建好后 git remote add）

set -euo pipefail

# 加载本地配置（可选）
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOCAL_CONFIG="$SCRIPT_DIR/../config.local.sh"
[ -f "$LOCAL_CONFIG" ] && . "$LOCAL_CONFIG"

# 优先级：环境变量 > config.local.sh > 默认值
WORKSPACE="${DSH_WORKSPACE:-${GIT_RELEASE_WORKSPACE:-$HOME/work}}"
GIT_NAME="${GIT_RELEASE_USER_NAME:-}"
GIT_EMAIL="${GIT_RELEASE_USER_EMAIL:-}"

if [ -z "$GIT_NAME" ] || [ -z "$GIT_EMAIL" ]; then
  echo "未配置 git 身份。请先在 config.local.sh 设置：" >&2
  echo "  GIT_RELEASE_USER_NAME=\"你的名字\"" >&2
  echo "  GIT_RELEASE_USER_EMAIL=\"你的邮箱\"" >&2
  echo "（模板见 config.example.sh）" >&2
  exit 1
fi

repo=""
lang="generic"
while [ $# -gt 0 ]; do
  case "$1" in
    --lang) lang="${2:-}"; shift 2 ;;
    --lang=*) lang="${1#*=}"; shift ;;
    -h|--help)
      echo "用法: bash init-repo.sh <仓库名> [--lang python|node|rust|go|generic]"
      exit 0 ;;
    *) repo="$1"; shift ;;
  esac
done

if [ -z "$repo" ]; then
  echo "用法: bash init-repo.sh <仓库名> [--lang python|node|rust|go|generic]" >&2
  exit 1
fi

case "$lang" in
  python|node|rust|go|generic) ;;
  *) echo "不支持的语言: $lang（可选 python|node|rust|go|generic）" >&2; exit 1 ;;
esac

dest="$WORKSPACE/$repo"

if [ -e "$dest" ]; then
  echo "目录已存在，停止：$dest" >&2
  exit 1
fi

mkdir -p "$dest"
cd "$dest"

git init -q -b main
git config --local user.name "$GIT_NAME"
git config --local user.email "$GIT_EMAIL"

# 通用忽略项
cat > .gitignore <<'EOF'
# 依赖与构建产物
node_modules/
dist/
build/
out/
target/

# Python
__pycache__/
*.py[cod]
.venv/
venv/
*.egg-info/
.pytest_cache/
.mypy_cache/

# C/C++
*.o
*.so
*.a
*.exe

# 日志与临时文件
*.log
.DS_Store
.tmp/

# 环境变量与密钥
.env
.env.*

# 编辑器
.vscode/
.idea/
*.swp
EOF

# 按语言追加
case "$lang" in
  python)
    printf 'pyproject.toml\n' > /dev/null  # 占位，不覆盖用户文件
    ;;
  node)
    cat >> .gitignore <<'EOF'

# Node
.npm/
coverage/
EOF
    ;;
  rust)
    cat >> .gitignore <<'EOF'

# Rust
Cargo.lock.bak
EOF
    ;;
  go)
    cat >> .gitignore <<'EOF'

# Go
*.test
*.out
vendor/
EOF
    ;;
esac

printf '# %s\n' "$repo" > README.md

git add .gitignore README.md
git commit -q -m "chore: 初始化仓库（$lang）"

echo "已初始化: $dest"
echo "  分支   : $(git symbolic-ref --short HEAD)"
echo "  身份   : $(git config --local user.name) <$(git config --local user.email)>"
echo "  语言   : $lang"
echo "  已忽略 : $(grep -cve '^\s*$' -e '^#' .gitignore) 条规则"
echo
echo "下一步："
echo "  1) 在 GitHub 建空仓库（不勾任何初始化文件），拿链接"
echo "  2) cd \"$dest\""
echo "  3) git remote add origin git@github.com:$GIT_NAME/$repo.git"
echo "  4) git push -u origin main"
