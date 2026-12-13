# DSH 插件发版详解

适用于 DSH 插件仓库。插件按发布机制分为**三种形态**，先判断自己属于哪种再动手。

## 发布链路总览

```
改代码 + 改版本号 + 写 CHANGELOG
        ↓
    跑测试全绿
        ↓
    提交代码 → 推送
        ↓
   打注释 tag → 单独推送 tag
        ↓
  GitHub Actions 触发 → 创建 Release（正文取自 CHANGELOG）
        ↓
 生成市场索引 docs/index.json → 校验 digest → 再提交索引
        ↓
   GitHub Pages 提供 index.json（DSH 从这里发现插件）
```

## 一、发版前检查

```bash
bash "$HOME/.dsh/skills/git-release/scripts/release-check.sh" vX.Y.Z
```

阻断项（必须修）：版本号不一致、CHANGELOG 缺段落或为空、tag 重复、工作区脏、`release.yml` 不在远端默认分支。

## 一点五、三种发布形态

不同插件仓库的实现不一样，先判断自己属于哪种：

| 形态 | 判定依据 | Release 正文 | 安装包 | 市场索引 | Pages |
|---|---|---|---|---|---|
| **A. CHANGELOG 型** | 有 `scripts/release-notes.mjs` | 从 `CHANGELOG.md` 提取 | Actions `npm pack` 作附件 | 手工改 `docs/index.json` | ✅ |
| **B. notes 文件型** | 有 `docs/releases/` 目录 | `docs/releases/<tag>.md` | `docs/pkg/*.tgz` 入库 | 脚本生成 | ✅ |
| **C. preset 型** | 有 `presets/` 目录 | 从 `CHANGELOG.md` 提取 | Actions `npm pack` 作附件 | **无** | **无** |

判断命令：

```bash
[ -f scripts/release-notes.mjs ] && echo "A. CHANGELOG 型"
[ -d docs/releases ] && echo "B. notes 文件型"
[ -d presets ] && echo "C. preset 型"
```

> **前提：仓库必须被识别为「DSH 插件」**，判据是 `cordis.patch.yml` 或 `package.json` 的 `dsh` 字段。
> 缺了任一标识，仓库会被当成普通项目，**上面三种形态的判断和插件专属检查会全部跳过**。
> `release-check.sh` 会检测「像插件但没标识」（有 `docs/index.json` / keywords 含 `dsh-plugin` /
> 依赖 `@deepseek-ai/schemastery`）并 FAIL 提示修复。

三个关键差异：

1. **默认分支**：`main` 与 `master` 都可能 —— 命令里一律 `$(git symbolic-ref --short HEAD)`，不要硬编码
2. **安装包**：只有 B 型把 tgz 入库并写 `tgzSha256`；A/C 型的 tgz 是 Release 附件，不入库
3. **preset 型**（C）不是插件，**不发市场索引、不配 Pages**

## 二、版本号与 CHANGELOG

`package.json` 的 `version` 与 tag **必须一致**（tag 去掉 `v` 前缀）。

CHANGELOG 格式（`release-notes.mjs` 按此解析）：

```markdown
# Changelog

## 0.5.7

- 第一条改动，一句话说清用户可见的变化。
- 第二条改动。

## 0.5.6

- ...
```

要求：
- 二级标题 `## X.Y.Z`，**不带 `v`**
- 段落非空
- 最新版本放最上面
- 一条一行 `-`，写用户能感知的变化，不写内部实现细节

## 三、提交与打 tag

> **B. notes 文件型必读**：`release.yml` 是从 **tag 指向的那个提交**里找 tgz 挂到 Release 的。
> 如果 tag 先打、tgz 后提交，**Release 的 assets 会是空的**，只能靠改 notes 再触发一次工作流补救。
> 所以 B 型必须在打 tag **之前**把 tgz 提交进去。详见 3.1。

```bash
branch="$(git symbolic-ref --short HEAD)"

# 1. 提交代码（B 型还要在这里一并提交 tgz，见 3.1）
git add package.json CHANGELOG.md index.js client.js ...
git commit -m "release: X.Y.Z 一句话概述"

# 2. 打注释 tag —— 按仓库类型二选一
#    方式 A（CHANGELOG 型，以及 C. preset 型）
git tag -a "vX.Y.Z" -m "vX.Y.Z: 一句话概述"
#    方式 B（notes 文件型，需先有 docs/releases/vX.Y.Z.md）
git tag -a "vX.Y.Z" -F docs/releases/vX.Y.Z.md

# 3. 先推代码
git push origin "$branch"

# 4. 确认工作流已在远端默认分支上（关键！见坑 3）
git ls-tree -r --name-only "origin/$branch" | grep '.github/workflows/release.yml'

# 5. 再单独推 tag —— 这一步触发 Release
git push origin "vX.Y.Z"
```

**第 3 步和第 5 步必须是两条独立命令**，不要写成 `git push origin $branch vX.Y.Z`。

### 3.1 B. notes 文件型：tgz 必须先于 tag 入库

**顺序不能错**：

```bash
# ① 改版本号 + 写 CHANGELOG
# ② 打包
node scripts/pack-release.mjs          # 产出 docs/pkg/<name>-X.Y.Z.tgz

# ③ 提交 tgz（关键！必须在打 tag 之前）
git add package.json CHANGELOG.md docs/pkg/<name>-X.Y.Z.tgz
git add docs/releases/vX.Y.Z.md
git commit -m "release: X.Y.Z 一句话概述"

# ④ 确认 tgz 已入库且无未提交改动
git ls-files docs/pkg/<name>-X.Y.Z.tgz      # 必须能列出
git status --short docs/pkg/                 # 必须为空

# ⑤ 打 tag —— 此时 tag 指向的提交里已经含 tgz
git tag -a "vX.Y.Z" -F docs/releases/vX.Y.Z.md
git push origin "$branch"
git push origin "vX.Y.Z"

# ⑥ 等 Actions 跑完，Release 的 assets 应含 tgz
# ⑦ 再生成并提交市场索引
node scripts/publish-market-index.mjs --commit "$(git rev-parse vX.Y.Z)"
node scripts/verify-index-digests.mjs
git add docs/index.json && git commit -m "chore: publish X.Y.Z in the plugin market index"
git push origin "$branch"
```

**`release-check.sh` 会拦截这三种情况**（B 型）：

| 情况 | 结果 |
|---|---|
| `docs/pkg/<name>-<目标版本>.tgz` 不存在 | ✗ 缺少本次版本的安装包 |
| 文件在磁盘但未 `git add` | ✗ 存在于磁盘但未入库 |
| 已入库但有未提交改动 | ✗ 有未提交改动 |

**A/C 型不受影响**：它们的 tgz 由 Actions 现场 `npm pack`，不入库。

### 3.2 如果已经踩了坑（Release assets 为空）

补救办法：改一下 `docs/releases/vX.Y.Z.md` 并推送，触发工作流的 `paths: docs/releases/**` 分支，
它会重新读取该 tag 的 notes 并上传 tgz。**但前提是 tgz 已经在这个 tag 的提交里** ——
否则补救也挂不上，只能等下个版本按正确顺序走。

## 四、确认 Release 已生成

本机无 `gh` CLI，用以下任一方式：

```bash
# 方式 A：查远端 tag 是否推上去了
git ls-remote --tags origin "refs/tags/vX.Y.Z"

# 方式 B：查 GitHub API（公开仓库无需 token）
curl -s "https://api.github.com/repos/<owner>/<repo>/releases/tags/vX.Y.Z" | head -20
```

若 Release 没生成：去仓库 Actions 页面手动 **Run workflow**，填入该 tag（`workflow_dispatch` 已配好）。

## 五、市场索引

两种实现，按仓库实际情况选用：

### A. 有生成脚本的（B. notes 文件型常见）

```bash
node scripts/pack-release.mjs                    # 打包（只新增本版 tgz）
node scripts/publish-market-index.mjs --commit "$(git rev-parse vX.Y.Z)"
node scripts/verify-index-digests.mjs            # 校验 tgz 的 sha256
git add docs/index.json docs/pkg/
git commit -m "chore: publish X.Y.Z in the plugin market index"
git push origin "$branch"
```

注意：`publish-market-index.mjs` **不接受手工填的 PENDING**，必须给完整 40 位 commit SHA。

### B. 手工维护 index.json 的（A. CHANGELOG 型常见）

编辑 `docs/index.json`，在 `versions` 数组新增一项，`source.commit` 填完整 SHA，然后提交。

## 六、GitHub Pages 配置（必须由用户完成）

**agent 做不了这件事**：无 GitHub token，`api.github.com/repos/.../pages` 也返回 `Not Found`。
**不要猜、不要反复 curl、不要因为 API 报错就断定没开。**

**请用户执行**：

1. 仓库 → **Settings** → 左侧 **Pages**
2. **Source**：**Deploy from a branch**
3. **Branch**：仓库默认分支（**`main` 还是 `master` 让用户看仓库实际显示的分支名，不要替用户假设**）
4. **Folder**：**`/docs`**
5. **Save**
6. 告诉 agent「已开好」

**前提**：仓库里必须有 `docs/.nojekyll`（否则 Pages 跑 Jekyll 会改写文件名）。

**用户回复后，agent 验证**：

```bash
curl -sL -o /dev/null -w "%{http_code}\n" --max-time 28 https://<owner>.github.io/<repo>/index.json
# 期望 200；首次部署要 1–2 分钟，不要连续探测
```

**注意**：C. preset 型不是插件，**没有**市场索引，不要给它配 Pages。

## 七、首次发版额外注意

1. 先推代码让 `release.yml` 落地，**再**单独推首个 tag（坑 3）
2. 首个版本号用 `0.0.1` 或 `0.1.0`，与 `package.json` 一致
3. 确认 `package.json` 的 `engines.dsh` 与目标 DSH 版本兼容
4. 市场索引的 `source.url` 用 `https://github.com/...`（SSH 地址用户装不了）

## 八、回滚一个已发版本

不要删 tag、不要 force push。正确做法：

1. 把 `package.json` 版本号提升到新版本（例如 0.5.8）
2. CHANGELOG 写清「回滚 0.5.7 的改动」
3. 按正常流程发 0.5.8

若市场索引里某版本有问题，在 `docs/index.json` 里**移除该版本条目**并提交，保留 tag 与 Release 作为历史记录。

---

## 九、普通代码项目（非插件、非技能）

上面各节都默认是 DSH 插件。普通代码项目**不适用**以下内容：

| 插件专属 | 普通项目 |
|---|---|
| `cordis.patch.yml` | 无 |
| 市场索引 `docs/index.json` | 无 |
| GitHub Pages | 无 |
| `docs/pkg/*.tgz` 安装包 | 无（或编译产物，通常不入库） |
| 必发 GitHub Release | **可选** |
| `engines.dsh` 兼容范围 | 无 |

### 保留的通用部分

这些照样适用，不要因为「不是插件」就跳过：

- **注释 tag**：`git tag -a vX.Y.Z -m "..."`，禁止轻量 tag
- **先推代码再推 tag**：两条独立命令
- **tag 不与已有重名**
- **工作区干净才打 tag**
- **版本号递增**

### 版本号来源不固定

脚本自动探测（读不到不报错，以 tag 为准）：

```
package.json      → version
pyproject.toml    → version = "x.y.z"
Cargo.toml        → version = "x.y.z"
VERSION           → 首行
都没有            → 纯 git tag（Go 项目常见）
```

### 初始化用脚本

```bash
bash "$HOME/.dsh/skills/git-release/scripts/init-repo.sh" <仓库名> --lang python|node|rust|go|generic
```

生成的 `.gitignore` 覆盖：依赖目录、构建产物、Python 缓存、C/C++ 目标文件、日志、密钥、编辑器目录。
这比手写可靠 —— 漏配 `.gitignore` 是普通项目最常见的污染源。
