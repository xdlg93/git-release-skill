# git-release 本地配置模板
#
# 用法：
#   cp config.example.sh config.local.sh
#   然后按自己的环境修改 config.local.sh
#
# config.local.sh 已在 .gitignore 中，不会被提交。
# 不创建该文件也能用 —— 所有值都有合理默认值。

# ── git 提交身份（新建仓库时写入 local 配置）────────────────────────
# 留空则跳过「身份检查」，也不会自动配置。
# 建议用 GitHub 的 noreply 邮箱，避免暴露真实邮箱。
GIT_RELEASE_USER_NAME=""
GIT_RELEASE_USER_EMAIL=""

# ── 代码仓库根目录 ────────────────────────────────────────────────
# 本 skill 约定：所有仓库都放在这个目录下（一仓库一子目录）。
# 留空则默认 $HOME/work
GIT_RELEASE_WORKSPACE=""

# ── 旧路径检查 ────────────────────────────────────────────────────
# 迁移过家目录的用户可能留下旧路径，提交时会被拦下。
# 多个用空格分隔；留空则完全跳过这项检查。
# 例：GIT_RELEASE_LEGACY_PATHS="/home/olduser"
GIT_RELEASE_LEGACY_PATHS=""

# ── 是否需要 Pages / 市场索引 ─────────────────────────────────────
# 仅 DSH 插件需要。普通项目与技能仓库留空即可。
GIT_RELEASE_PAGES_OWNER=""

# ── 隐私保护 ──────────────────────────────────────────────────────
# 你自己的账号/邮箱/真实姓名，提交时会被拦截。
# 多个用空格分隔；留空则跳过「精准匹配」这一项（通用密钥/邮箱检查仍然生效）。
# 例：GIT_RELEASE_PRIVATE_TERMS="yourname your@email.com"  # privacy-ok 占位示例
GIT_RELEASE_PRIVATE_TERMS=""

# 通用个人信息（邮箱/手机号/内网IP）的处理方式：
#   留空  → 只警告，人工判断（推荐）
#   非空  → 直接判为泄露（严格模式，文档里写示例邮箱也会被拦）
GIT_RELEASE_PRIVACY_STRICT=""

# 允许公开署名的文件（正则）。LICENSE 的版权署名属合理公开。
GIT_RELEASE_PRIVACY_ALLOW_FILES="LICENSE|LICENSE\.|AUTHORS|COPYING"
