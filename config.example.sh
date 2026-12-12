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
