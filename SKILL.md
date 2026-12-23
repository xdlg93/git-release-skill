---
name: git-release
description: 在本机执行 git 提交、推送、打 tag、发 Release、更新插件市场索引时使用。覆盖日常迭代与 DSH 插件发版两种场景；内置本机真实踩过的坑（checkout 丢改动、reset 破坏历史、tag 与工作流时序、分支名混用、身份缺失、HTTPS 推送失败）与只读体检脚本。提供标准 .gitignore 模板，自动排除截图、临时脚本、日志等非源码产物，并新增 .gitignore 模板。当用户说「提交」「提交 git」「只提交」「发版」「提交并发版」「打 tag」「更新市场索引」「推送到 GitHub」「哪些文件不该提交」「.gitignore」，或 agent 即将执行任何 git 写操作时，必须先加载本技能。技能内规定了「提交」与「发版」的明确分界，遇到「提交 git」这类模糊说法必须先问用户，不得默认只提交或默认发版。
---

# git-release

本机 git 操作的唯一执行标准。**先体检，再动手；破坏性命令一律禁止。**

## 本技能的定位与边界

本技能是一套**检查工具与操作规范**：脚本只做诊断，**由你（加载本技能的 agent）决定并执行后续动作**。

| 脚本提供 | 脚本不做（由你来做） |
|---|---|
| 检查脚本（只读） | 改代码、删文件、改历史 |
| 问题清单与修复建议 | 移出暂存区、删仓库、吊销密钥 |
| 操作流程与红线 | 强制阻断提交 |

**流程**：脚本扫描 → 你把报告呈现给用户 → 用户决定 → 你执行。

用户明确要求跳过某项检查时，**你可以跳过并继续提交** ——
本技能的脚本只返回信号（退出码），不构成强制拦截。

## 指令分流：先判断用户要什么

**收到任何 git 指令，第一步不是执行，是判断这次做哪件事。判断错了，后面全错。**

### 四类指令

| 用户说 | 含义 | 走哪条 |
|---|---|---|
| **「提交」「提交代码」「只提交」「提交不发版」** | 只 commit + push，**不发版** | 工作流 A |
| **「发版」「提交并发版」「打个版本」** | commit + 升版本 + tag + Release + 索引 | 工作流 C |
| **「推到新仓库」「建仓库」** | 首次推送 | 工作流 B |
| **「体检」「检查一下」** | 只跑 preflight，不动仓库 | 只读脚本 |

### 遇到模糊说法：先问，不要猜

以下说法**不明确**，必须先问一句再动手：

- 「提交 git」← 可能是只提交，也可能含发版
- 「同步一下」「推上去」「弄一下」

**问法**（一句话，给两个选项）：

> 检测到这是插件仓库，当前 `vX.Y.Z`。
> 这次要 **A) 只提交推送**，还是 **B) 提交 + 发版（升到 `vX.Y.(Z+1)`）**？

### 例外：用户已明说就跳过询问

| 用户说 | 直接走 |
|---|---|
| 「只提交」「先不发版」「不改版本」 | 工作流 A，不要问 |
| 「发版」「提交并发版」 | 工作流 C，不要问 |

### 为什么必须问

版本号是**不可逆的对外承诺**：

- **该发没发** → 用户装不到新版，以为代码没更新
- **不该发却发了** → 版本号被日常改动污染，还要写回滚说明

两边都是真损失。所以**模糊时问一句，比猜错强**。

## 适用范围

**具体做哪件事，由上面「指令分流」决定。** 本技能覆盖：

- **日常迭代**：提交、推送、分支、回滚（任何项目）→ 工作流 A
- **DSH 插件发版**：打 tag → GitHub Release → GitHub Pages 市场索引（仅插件仓库）→ 工作流 C
- **普通代码项目**：初始化、发版、打 tag（非插件、非技能）→ 工作流 D

### 跨 agent 使用说明

本技能不绑定 DSH，其他 agent（Claude Code、Cursor、Codex 等）同样可用。分三层看：

| 部分 | 可移植性 | 说明 |
|---|---|---|
| `scripts/*.sh` | ✅ 完全通用 | 只依赖 bash + git + node，与宿主无关 |
| `references/pitfalls.md`、`recovery.md` | ✅ 通用 | git 与 GitHub 的通用规律 |
| `references/release.md` | ⚠️ 部分专属 | 市场索引/Pages 那几节仅 DSH 插件适用，其他项目忽略即可 |

宿主相关的内容集中在两处，换宿主时按实际环境调整：

1. **技能安装路径**：DSH 用 `~/.dsh/skills/`；其他 agent 用各自的 skills 目录（不少也认 `~/.agents/skills/`）
2. **本地约定**：remote 用 SSH、旧路径检查等 —— 通过 `config.local.sh` 配置，见下文

## 零、本地配置（可选）

脚本不含任何个人账号或路径，全部通过 `config.local.sh` 注入：

```bash
cp config.example.sh config.local.sh   # 然后按自己的环境修改
```

| 变量 | 用途 | 不设时 |
|---|---|---|
| `GIT_RELEASE_USER_NAME` | 新建仓库时写入的身份 | 不自动配置，报错时给通用提示 |
| `GIT_RELEASE_USER_EMAIL` | 同上 | 同上 |
| `GIT_RELEASE_WORKSPACE` | 代码仓库根目录 | `$HOME/work` |
| `GIT_RELEASE_LEGACY_PATHS` | 要拦截的废弃路径（空格分隔） | 跳过该检查 |
| `GIT_RELEASE_PAGES_OWNER` | GitHub Pages 用户名 | 用 `<owner>` 占位符 |

`config.local.sh` 已在 `.gitignore` 中，不会误提交。
**不创建该文件也能用** —— 通用检查全部生效，只有本机专属项用默认值或跳过。

## 一、开工前：30 秒体检（每次 git 写操作前必做）

```bash
bash "$HOME/.dsh/skills/git-release/scripts/preflight.sh"
```

只读脚本，不改仓库。任何 `FAIL` 必须先处理，`WARN` 要看一眼再决定。

**新建仓库时**，先配好**仓库内**身份（若报「git 身份未配置」）：

```bash
git config --local user.name  "你的名字"
git config --local user.email "你的邮箱"
```

（在 `config.local.sh` 里设了 `GIT_RELEASE_USER_NAME` / `GIT_RELEASE_USER_EMAIL` 的话，
`preflight.sh` 会把实际命令直接打出来，复制即可。）

**建议只用 `--local`，不要配 `--global`。**

- git 查找顺序是 `local` → `global` → `system`，只要仓库内配了就能正常提交（已实测）
- 全局为空 = 每个仓库的身份显式可见、可审计，不会让某个仓库悄悄继承一个不对的身份
- 代价：**每个新仓库都要配一次**，漏配就会 `fatal: empty ident name`

已有仓库多数已在仓库内配好；漏配的补一次即可。
`preflight.sh` 第 3 项会检查这一条。

## 二、红线（无条件禁止）

| 禁止 | 为什么 |
|---|---|
| `git checkout <file>` / `git checkout -- .` | **静默丢弃未提交改动，无回收站**。本机真实事故：丢过整个 client.js |
| `git reset --hard` | 同上，且会改写当前分支指针 |
| `git clean -fd` | 删除未跟踪文件，不可恢复 |
| `git add -A` / `git add .` | 会把 `.env`、日志、构建产物带进提交 |
| 对已存在的 tag 再 `git tag -a` | `fatal: tag already exists`，必须换版本号 |
| `git push --force` | 除非用户明确要求并说明原因 |
| 硬编码 `main` / `master` | 本机两个分支名都有在用，见下文 |
| 硬编码废弃的旧路径 | 迁移过家目录的机器会失效；一律用 `$HOME` 或配置里的新路径 |
| 把个人账号/邮箱/路径写进要开源的代码 | 推送后收不回来，见第九章 |
| 在 remote URL 里放 token | 会写进 `.git/config`，分享仓库即泄露 |

需要撤销工作区改动时，正确做法是 **先 `git stash` 或先提交**，再操作。

## 三、分支名：自适应，不假设

本机历史仓库 `main` 与 `master` 混用。**永远这样取当前分支**：

```bash
branch="$(git symbolic-ref --short HEAD)"
```

**约定：今后新建仓库一律用 `main`**；历史仓库保持原样，不去迁移、不改历史。

## 四、工作流 A：日常迭代提交

> **这条流程到 `git push` 就结束，不发版**（不升版本、不打 tag、不建 Release、不更新索引）。
> 用户要的是发版时，走**工作流 C**；不确定就先按「指令分流」问一句。

```bash
# 1. 看清现状
git status --short
git diff --stat

# 2. 体检
bash "$HOME/.dsh/skills/git-release/scripts/preflight.sh"

# 3. 只暂存明确要提交的文件（逐个指定，不用 -A）
git add path/to/file1 path/to/file2

# 4. 复核暂存内容，确认没有意外文件
git diff --cached --stat

# 5. 提交（Conventional Commits：feat/fix/docs/chore/test/refactor）
git commit -m "fix: 一句话说清改了什么"

# 6. 推送（remote 必须是 SSH）
git push origin "$(git symbolic-ref --short HEAD)"

# 7. 回读确认真的推上去了
git status --short --branch
git log --oneline -1
```

提交前若 `preflight.sh` 报「旧路径」违规，**先修掉再提交**（拦截哪些路径由 `GIT_RELEASE_LEGACY_PATHS` 决定）。

### 4.1 只提交源码：排除开发产物

会话在仓库里开发时，会顺手产生**截图、临时脚本、调试日志、测试导出**。
这些**不是源码**，不该进版本库。三层防线：

#### 第一层：`.gitignore`（推荐，一劳永逸）

新仓库直接复制标准模板：

```bash
cp "$HOME/.dsh/skills/git-release/templates/standard.gitignore" .gitignore
```

模板已覆盖：

| 类别 | 忽略 | 保留 |
|---|---|---|
| 依赖构建 | `node_modules/`、`dist/`、`build/` | — |
| **截图** | `*.png` `*.jpg` `*.gif` `*.webp` | `icon.svg`、`docs/icons/**` |
| **临时脚本** | `tmp-*`、`scratch-*`、`*.tmp` | — |
| 日志调试 | `*.log`、`debug-*`、`dump-*` | — |
| 测试产物 | `coverage/`、`test-results/` | `test/*.test.mjs` |
| 运行数据 | `hosts.json`、`known_hosts.json` | — |
| 密钥 | `.env`、`*.pem`、`secrets/` | `.env.example` |
| 过程稿 | `docs/archive/`、`docs/方案-*.md` | `docs/*.md` |

> ⚠️ 已有仓库**不要直接覆盖** `.gitignore`，先对比再合并：
> ```bash
> diff .gitignore "$HOME/.dsh/skills/git-release/templates/standard.gitignore"
> ```

#### 第二层：逐个 `git add`（红线已规定）

```bash
# ✅ 逐个指定
git add index.js client.js package.json

# ❌ 禁止
git add -A
git add .
```

#### 第三层：提交前复核（`preflight.sh` 会拦）

```bash
# 看暂存了什么
git diff --cached --stat

# 手工检查是否有不该提交的文件
git diff --cached --name-only | grep -E '\.(png|jpg|log|tmp)$'
# 有输出就说明混进了产物，用 git restore --staged <file> 撤出
```

**`preflight.sh` 的「暂存内容检查」会自动拦住**：截图、日志、临时脚本、`node_modules`。

### 4.2 工作区目录规则：仓库目录 vs 非仓库目录

工作区顶层目录分两类，**处理方式不同**：

| 类型 | 判断方法 | 规则 |
|---|---|---|
| **仓库目录** | 含 `.git/` | 严格区分源码与产物，三层防线 |
| **非仓库目录** | 不含 `.git/` | 不涉及 git，但文件也不能散落到工作区根目录 |

```bash
# 判断某个目录是不是仓库
[ -d "$WORKSPACE/<目录>/.git" ] && echo "仓库" || echo "非仓库"
```

### 4.3 非源码文件放哪里：归档目录

**最省心的做法是让产物根本不进仓库** —— 天然不存在误提交的可能。

| 目录 | 存什么 | 谁写入 |
|---|---|---|
| `_scratch/` | 临时产物：截图、调试脚本、导出数据、一次性验证文件 | 会话 |
| `<项目>-archive/` | 某项目的归档：旧方案稿（v1/v2/v3）、需求文档、调试截图 | 会话/用户 |
| `archive/` | 跨项目的历史归档 | 用户 |
| `browser-shots/` | 浏览器截图 | 工具/会话 |
| `generated-images/` | 生成的图片 | 工具/会话 |

```bash
# 源码在仓库里
$WORKSPACE/my-plugin/index.js          ← ✅ 提交

# 产物放仓库外，天然不在任何 git 仓库内
$WORKSPACE/_scratch/my-plugin-shots/*.png        ← ❌ 不会进仓库
$WORKSPACE/my-plugin-archive/old-designs/*.md    ← ❌ 不会进仓库
```

**判断某个文件该不该进仓库**（任一条命中 → 放归档目录）：

1. 是调试截图 / 日志 / 临时脚本
2. 是设计过程稿（v1/v2/v3 方案），不是最终文档
3. 是一次性的验证产物
4. 用户明确说不入库

**实例**：某插件开发产生了需求文档、5 份旧方案稿、28 张调试截图，
全部归档到 `<项目>-archive/`，仓库里只有 16 个源码文件。

### 4.4 三个职责边界

| 事项 | 谁负责 |
|---|---|
| 目录规则声明 | `AGENTS.md`（工作区级，每个会话自动加载） |
| 文件归档 | 用户手动，或会话按规则执行 |
| **git 提交** | **本 skill**，由专门的 git 会话处理 |

**不要在普通开发会话里直接 `git add` / `git commit`** ——
交给加载了本 skill 的会话，它会跑体检、逐个 add、按流程发版。

## 五、工作流 B：新仓库首次推送

> **第 1 步必须由用户完成，agent 不要代做、不要猜、不要反复试。**
> 详见 §5.1「两件必须由用户做的事」。

1. **请用户**去 GitHub 手动建**空仓库**（不要勾 README / .gitignore / LICENSE），
   建好后请用户告知仓库地址。**在用户回复之前，不要尝试 `git push`**
2. **仓库目录必须建在工作区里**：`$GIT_RELEASE_WORKSPACE/<仓库名>/`（默认 `$HOME/work`）
   —— **绝对不要**在 `~/.dsh/skills/` 或其他运行时目录里 `git init`
3. 本地 `git init -b main`
4. **配仓库内身份**（本机全局为空，不配就无法提交）：
   ```bash
   git config --local user.name  "你的名字"
   git config --local user.email "你的邮箱"
   ```
5. 加 `.gitignore`，首次提交
6. **remote 用 SSH**：`git remote add origin git@github.com:<user>/<repo>.git`
7. 先推默认分支：`git push -u origin main`
8. **若仓库带 GitHub Actions 工作流，先确认工作流已落在默认分支上，再单独打 tag**
   （否则首个 tag 不会触发工作流，Release 会丢）
9. 验证：`git ls-remote origin` 能看到分支

### 仓库位置铁律

所有仓库都在**同一个工作区目录下**，每个仓库一个子目录：

```
$GIT_RELEASE_WORKSPACE/       # 默认 $HOME/work
├── <仓库 A>/
├── <仓库 B>/
└── <新仓库>/
```

工作区路径在 `config.local.sh` 的 `GIT_RELEASE_WORKSPACE` 中设置。

**为什么不能在 `~/.dsh/skills/` 里建仓库**：那里是 DSH 的**运行时目录**，
在里面放 `.git` 会带来三类问题：

1. 技能目录会被 DSH 扫描，`.git` 里的对象/钩子可能被误读
2. `~/.dsh` 下的内容可能被备份/同步/清理任务处理，git 仓库容易被破坏
3. 目录职责混淆：**技能目录放「已安装的技能」，工作区放「要开发/发布的仓库」**

### 技能类仓库：工作区为源，技能目录用软链接

```
$GIT_RELEASE_WORKSPACE/<repo>/        ← git 仓库，唯一事实源
              ↑ 软链接
~/.dsh/skills/<skill-name>             ← 运行时入口（无 .git）
```

```bash
ln -s "$GIT_RELEASE_WORKSPACE/<repo>" ~/.dsh/skills/<skill-name>
```

改工作区源码 = 改技能，**立即生效，不需要任何同步动作**。

**为什么这里可以用软链接**（与「文档别名用 cp」的规则不冲突）：

| 用途 | 读取方式 | 软链接结果 |
|---|---|---|
| 文档预览 | `lstat`（`workspace-files`） | ❌ 拒绝，提示「不是普通文件」 |
| **skill 加载** | `realpath` + `readFile`（`skill-filesystem`） | ✅ **正常** |

所以 skill 目录用软链接：**加载正常**，只是**在界面里点开 `SKILL.md` 无法预览**。
能接受这个代价就用软链接（推荐，避免双副本脱节）；想能在界面查看就用 `cp` 复制，但要记得改完重新复制。

### 5.1 两件必须由用户做的事

**agent 没有 GitHub 凭据，这两件事做不了。不要猜、不要试、不要假装做过了。**
正确做法是：**把步骤讲清楚 → 请用户操作 → 等用户明确回复「已完成」→ 再继续。**

---

#### 第 1 件：新建空仓库（首次推送前）

**时机**：本地已提交，准备第一次推送之前。

**请用户执行**：

1. 打开 <https://github.com/new>
2. **Owner** 选自己的账号
3. **Repository name** 填仓库名（与本地目录名一致）
4. 可见性按需选择
5. **不要勾选**「Add a README file」「Add .gitignore」「Choose a license」
   —— 勾了会让远端已有提交，`git push` 会被拒绝
6. 点 **Create repository**
7. 把仓库地址告诉 agent

**agent 在等待期间不要做**：

- 反复 `git push` 试探（每次都会失败，浪费时间）
- 尝试用 API / `gh` 创建（本机无 `gh`，也无 token）
- 假定仓库已存在就往下走

**用户回复后，agent 执行**：

```bash
git remote add origin git@github.com:<user>/<repo>.git
git push -u origin main
git ls-remote origin refs/heads/main   # 回读验证
```

---

#### 第 2 件：开启 GitHub Pages（首次发版前）

**时机**：首次发版之前。**只对需要市场索引的插件仓库（A/B 型）适用**；
C 型 preset 与普通代码项目不需要。

**请用户执行**：

1. 打开仓库 → **Settings**
2. 左侧选 **Pages**
3. **Source** 选 **Deploy from a branch**
4. **Branch** 选仓库的默认分支
   —— ⚠️ **`main` 还是 `master` 由仓库决定，让用户看仓库实际显示的分支名再选**
5. **Folder** 选 **`/docs`**
6. 点 **Save**
7. 告诉 agent「已开好」

**agent 在等待期间不要做**：

- 反复 `curl` 探测（Pages 首次部署要 1–2 分钟，频繁探测只会得到 404）
- 尝试用 API 配置 Pages（需要 token 且权限不足，实测返回 `Not Found`）
- 因为 API 返回 `Not Found` 就断定没开（API 结果不可靠，以实际访问为准）

**用户回复后，agent 执行**：

```bash
curl -sL -o /dev/null -w "%{http_code}\n" --max-time 28 \
  "https://<owner>.github.io/<repo>/index.json"
# 期望 200；若仍 404 或超时，等 1–2 分钟再试一次，仍不行再问用户
```

---

#### 请用户时的汇报模板

```text
接下来需要你做 2 件事（我做不了，因为没有 GitHub 凭据）：

① 新建空仓库
   打开 https://github.com/new
   Owner 选 <你的账号>，名字填 <repo>
   注意：不要勾 README / .gitignore / LICENSE
   建好后把地址发我

② 开启 Pages（发版前）
   Settings -> Pages -> Source: Deploy from a branch
   Branch: <仓库默认分支> -> Folder: /docs -> Save

两件都做完后告诉我，我再继续推送 / 发版。
```

## 六、工作流 C：DSH 插件发版

详细步骤见 `references/release.md`。**顺序不可调换**：

```bash
# 1. 改版本号 + 写 CHANGELOG / docs/releases（两者必须同步）
# 2. 跑测试，必须全绿
# 3. 【B. notes 文件型专属】先打包 tgz —— 必须在打 tag 之前
node scripts/pack-release.mjs

# 4. 提交代码（B 型连同 docs/pkg/<name>-X.Y.Z.tgz 一起提交）
git add <files> [docs/pkg/<name>-X.Y.Z.tgz]
git commit -m "release: X.Y.Z 概述"

# 5. 打注释 tag（tag 名必须与 package.json 版本一致）
git tag -a "vX.Y.Z" -m "vX.Y.Z: 一句话"

# 5b. 【必做】发布说明隐私检查 + 人工逐行复核
bash "$HOME/.dsh/skills/git-release/scripts/privacy-scan.sh" . --release vX.Y.Z
git tag -l --format='%(contents)' "vX.Y.Z"   # 逐行读 tag 注释
# 有 FAIL 就改，改完重打 tag；确认干净再往下

# 6. 先推代码，再单独推 tag（分开两次！）
git push origin "$(git symbolic-ref --short HEAD)"
git push origin "vX.Y.Z"

# 7. 等 Actions 跑完，确认 Release 建出且 assets 含 tgz
# 8. 生成并提交市场索引（如仓库有脚本）
```

发版前必跑 `release-check.sh`，校验版本号一致性、CHANGELOG 段落、**发布说明隐私（3b）**、
tag 是否重复、工作流是否就位。

> **发布说明会永久公开**：Release 正文 / tag 注释 / CHANGELOG 里的服务商名、
> 真实 IP、具体 key 文件名都算泄露。详见 §6.5。

> **B. notes 文件型最常踩的坑**：tag 打在 tgz 入库之前 → Release 建出来了但 **assets 为空**。
> 因为 `release.yml` 是从 tag 指向的那个提交里找 tgz 的。
> `release-check.sh` 会拦截这种情况；详见 `references/release.md` 3.1。

### 6.0 发版前必读：事实必须现查，不能凭记忆

**版本号、tag、提交、索引状态都会变。会话上文里的数字可能已经过期。**

真实事故：某次会话里 agent 接着上文说「当前是 0.5.6」，
实际仓库已经是 0.5.7 —— 因为中间另一个会话发过版。
凭记忆汇报，用户会以为发版发错了。

#### 规矩

| 禁止 | 要求 |
|---|---|
| ❌「当前版本是 0.5.6」（凭上文） | ✅ 先跑命令读出来，再引用 |
| ❌「已经有 v0.5.6 这个 tag 了」 | ✅ `git tag` 列一遍 |
| ❌「索引里有 0.5.6」 | ✅ 读 `docs/index.json` |
| ❌ 接着上一轮的话说「还是 0.5.6」 | ✅ 每轮重新读 |

**这条对「事实类数字」一律适用**：版本号、tag 数量、commit sha、
分支名、索引里的条目、已发布的版本列表。

#### 一条命令读完

```bash
bash "$HOME/.dsh/skills/git-release/scripts/state.sh"
```

输出示例：

```text
分支  : main
版本  : 0.5.6  (来源: package.json)
HEAD  : 812b22e chore: publish 0.5.6 in the docs market index
Tag   : 共 15 个，最高 v0.5.6
        最近: v0.5.6 v0.5.5 v0.5.4 v0.5.3 v0.5.2
远端  : git@github.com:...  (领先 0 / 落后 0)
工作区: 干净
索引  : docs/index.json 最新条目 0.5.6 @ 8cbd84e
```

**只读**，不改任何东西。可以随时跑。

#### 也可以手跑

```bash
grep '"version"' package.json        # 版本
git tag --sort=-version:refname | head -5   # 最近的 tag
git log --oneline -3                 # 最近提交
git status --short --branch          # 分支与工作区
```

#### 什么时候必须现查

- **每次发版前**（决定升哪个号）
- **每次汇报前**（引用任何版本/sha/数量）
- **跨会话接手时**（另一个会话可能已经发过版）
- **用户问「现在是什么版本」时**

`release-check.sh` 和 `state.sh` 都会读实际文件，**不要用它们之外的记忆**。

### 6.1 版本号规则

`X.Y.Z`，tag 为 `vX.Y.Z`，**必须与 `package.json` 的 `version` 完全一致**（去掉 `v`）。

| 情况 | 升哪位 | 例 |
|---|---|---|
| 首个版本 | `0.1.0` 或 `0.0.1` | 两种都常见，按仓库自己的习惯定，之后保持一致 |
| 加功能（feat） | **MINOR** | `0.1.6` → `0.1.7` 若含新功能；`0.2.0` → `0.3.0` |
| 只修 bug（fix） | **PATCH** | `0.5.1` → `0.5.2` |
| 破坏性变更 | **MINOR**（0.x 阶段） | 0.x 语义下 MINOR 可含破坏性变更 |

典型演进（真实项目）：`0.1.0 → 0.2.0 → 0.2.1 → … → 0.5.6`，
或 `0.0.1 → 0.0.2 → … → 0.0.7`。都是 0.x 阶段，PATCH 用于修 bug，MINOR 用于加功能。

**禁止**：复用已存在的版本号、跳过版本号、tag 与 `package.json` 不一致。
`release-check.sh` 会校验这三条。

### 6.2 tag 与 Release 日志（每次都做，不可省）

**每次发版都必须有**：注释 tag 消息 + Release 正文。

| 形态 | tag 形式 | Release 正文来源 |
|---|---|---|
| **A. CHANGELOG 型**、**C. preset 型** | 注释 tag（`-a -m`） | `CHANGELOG.md` 对应段落，由 `scripts/release-notes.mjs` 提取 |
| **B. notes 文件型** | 注释 tag（`-a -F`） | `docs/releases/vX.Y.Z.md` 文件 |

（形态判定见 `references/release.md` 的「三种发布形态」。）

```bash
# 方式 A：CHANGELOG 提取型
git tag -a "vX.Y.Z" -m "vX.Y.Z: 一句话概述"

# 方式 B：notes 文件型
git tag -a "vX.Y.Z" -F docs/releases/vX.Y.Z.md
```

**禁止用轻量 tag**（`git tag vX.Y.Z` 不带 `-a`）。
有的老仓库历史 tag 是轻量的（`git tag` 不带 `-a`），属历史遗留，**新发版一律用注释 tag**。

Release 正文必须**有实质内容**，不能只剩 GitHub 自动生成的 `Full Changelog`。

### 6.3 首次发版：请用户开启 Pages

**这是必须由用户完成的操作，agent 做不了**（无 GitHub token，API 权限也不足）。
完整步骤、等待期间的注意事项、请用户的汇报模板见 **§5.1 第 2 件**。

要点回顾：

| 项 | 值 |
|---|---|
| 路径 | 仓库 → Settings → Pages |
| Source | **Deploy from a branch** |
| Branch | 仓库默认分支（**`main` 或 `master` 由用户看仓库实际分支名决定，不要猜**） |
| Folder | **`/docs`** |
| 前提文件 | `docs/.nojekyll` 必须存在（否则 Jekyll 会改写文件名） |

**流程**：请用户操作 → 等用户回复「已开好」→ agent 再验证：

```bash
curl -sL -o /dev/null -w "%{http_code}\n" --max-time 28 "https://<owner>.github.io/<repo>/index.json"
# 期望 200；刚配置要等 1–2 分钟，不要因为一次 404 就反复探测
```

**例外**：C. preset 型（有 `presets/` 目录）不是插件，**没有市场索引，也不需要 Pages**。

### 6.4 提交/发版成功后必须汇报（固定格式）

**任何一次成功提交或发版，都用这个格式汇报。** 字段固定、顺序固定，
不适用的写「无」并注明原因 —— **不要省略字段**。

表格的作用不是排版，是**强制逐项核对**：写「无」之前必须先确认它真的不存在。

#### 发版

````markdown
## X.Y.Z 已发布

| 项目 | 内容 |
|---|---|
| 提交 | `<sha>` 提交信息 |
| 版本 | `X.Y.Z` |
| Tag | `vX.Y.Z` |
| Tag commit | `<sha>` |
| Release | https://github.com/<owner>/<repo>/releases/tag/vX.Y.Z |
| 市场索引 | `<sha>`（索引提交）+ https://<owner>.github.io/<repo>/index.json |
| 安装包 | `docs/pkg/<repo>-X.Y.Z.tgz`（sha256: `<摘要>`） |
````

#### 普通提交（不发版）

````markdown
## `<sha>` 已提交

| 项目 | 内容 |
|---|---|
| 提交 | `<sha>` 提交信息 |
| 版本 | 无（本次不发版） |
| Tag | 无（本次不打 tag） |
| Tag commit | — |
| Release | 无（未发版） |
| 市场索引 | 无（非插件仓库 / 未发版） |
| 安装包 | 无（非插件仓库 / 未发版） |
````

**技能仓库、普通代码项目**：后五项通常都是「无」，照写，并注明原因
（如「技能仓库不适用版本号」）。

**插件仓库**：七项必须全部有实际值。

#### 汇报前逐项回读

```bash
bash "$HOME/.dsh/skills/git-release/scripts/state.sh"   # 版本 / tag / HEAD / 远端
git ls-remote --tags origin "refs/tags/vX.Y.Z"          # tag 真在远端
git rev-parse "vX.Y.Z^{commit}"                          # Tag commit
curl -sL -o /dev/null -w "%{http_code}\n" --max-time 28 \
  "https://<owner>.github.io/<repo>/index.json"          # 索引 200
```

**不能只贴命令退出码，也不能沿用会话上文里的旧数字**（见 §6.0）。

#### 安装包按仓库区分（已核实）

| 仓库类型 | 安装包形态 |
|---|---|
| **B. notes 文件型** | `docs/pkg/*.tgz` 入库，索引带 `tgzSha256` |
| **A. CHANGELOG 型**、**C. preset 型** | 不入库，Release 附件由 Actions `npm pack` 现场打包 |

### 6.5 发布说明隐私检查（对外文本会公开）

**Release 正文、tag 注释、CHANGELOG 段落都是公开内容，会永久留在 GitHub 上。**
普通的代码隐私扫描（`--staged`）只看代码里的账号/密钥，**扫不到发布说明里的运营信息**。

#### 真实事故

某次发版的 Release 正文写了：

```text
A real Vultr host was connected with id_ed25519_vultr after the
correct public key was added.
```

一句话泄露了三样东西：

| 泄露项 | 为什么是泄露 |
|---|---|
| `Vultr` | 暴露你在用哪家 VPS 服务商 |
| `id_ed25519_vultr` | 暴露密钥命名习惯与环境对应关系 |
| 「real host」+ 上下文 | 暴露有真实主机在验证、规模线索 |

**当时 `privacy-scan.sh --staged` 全部漏过**，因为它只匹配账号/邮箱/token/私钥/内网 IP。

#### 检查命令

```bash
bash "$HOME/.dsh/skills/git-release/scripts/privacy-scan.sh" . --release vX.Y.Z
```

扫描三个来源：

- `docs/releases/vX.Y.Z.md`
- `CHANGELOG.md` 的 `## X.Y.Z` 段落
- tag `vX.Y.Z` 的注释（本地已存在时）

#### 五类拦截

| # | 检查 | 级别 | 例 |
|---|---|---|---|
| R1 | 服务商 / 云厂商名 | **FAIL** | Vultr、DigitalOcean、Linode、Hetzner、阿里云、腾讯云、EC2、Azure… |
| R2 | 公网 IPv4 | **FAIL** | `144.202.101.217`（内网与 RFC 5737 保留段放行） |
| R3 | 具体 key 文件名（带后缀） | **FAIL** | `id_ed25519_vultr`（`id_ed25519` 本身放行） |
| R4 | 真实域名 | WARN | 非 `example.com` / `github.com` 等公共域 |
| R5 | 具体设施 / 规模 | WARN | 「生产环境」「3 台服务器」 |

`release-check.sh` 已把 R1-R5 接为**阻断项 3b**，不过不能发版。

#### 允许的说法

| ❌ 不要写 | ✅ 改成 |
|---|---|
| A real Vultr host was connected… | Verified on a real host |
| 用 `id_ed25519_vultr` 登录 | 用私钥登录 |
| 在 144.202.101.217 上测试 | 在真实主机上测试 |
| 在 3 台生产服务器验证 | 已在多台主机验证 |

确有必要提及时，行尾加 `privacy-ok` 豁免。

#### 自动扫描通过 ≠ 可以发布

脚本只能匹配已知模式。**发布前必须人工逐行读一遍**：

```bash
# 1. Release 正文（docs/releases/vX.Y.Z.md 或 CHANGELOG 段落）
cat docs/releases/vX.Y.Z.md

# 2. tag 注释（会显示在 GitHub Release 页）
git tag -l --format='%(contents)' "vX.Y.Z"

# 3. CHANGELOG 该版本段落
sed -n '/^## X.Y.Z$/,/^## /p' CHANGELOG.md
```

**读的时候问自己**：这句话会不会告诉别人我用什么服务商、哪台机器、怎么配置的？

#### 已经泄露了怎么办

发布说明一旦推送，**改历史也清不掉**（GitHub 会缓存、可能被 fork）。优先级：

1. **先止血**：编辑 Release 正文（GitHub 网页可直接改），重打 tag 注释
2. **再清历史**：`git filter-repo` 或重建历史（需用户明确同意）
3. **换密钥**：如果泄露了 key 文件名但私钥本身没泄露，通常不必换；如果私钥可能泄露，**立刻吊销**

详见 `references/privacy.md`。

## 七、工作流 D：普通代码项目

**既不是 DSH 插件、也不是 skill 的代码项目**（Python/Go/Rust/Node 工具、脚本集合等）。

### 7.1 项目类型识别（排除法）

`release-check.sh` 自动判断，也可用 `--type` 显式指定：

| 判定 | 条件 |
|---|---|
| DSH 插件 | 有 `cordis.patch.yml`，或 `package.json` 含 `dsh` 字段 |
| 技能仓库 | 根目录有 `SKILL.md` |
| **普通代码项目** | **以上都不是** |

```bash
bash "$HOME/.dsh/skills/git-release/scripts/release-check.sh" v1.2.3 . --type general
```

#### 插件标识缺失会被误判（已加检查）

判定靠的是**显式标识**。如果新建的插件仓库忘了加 `cordis.patch.yml` 和 `package.json` 的 `dsh` 字段，
它会被当成「普通项目」，**静默跳过市场索引、Pages、Release 工作流等全部插件检查** —— 发版流程会走错分支。

`release-check.sh` 会检测「像插件但没标识」的情况并 **FAIL**，判据是以下任一：

| 迹象 | 说明 |
|---|---|
| 存在 `docs/index.json` | 市场索引文件，只有插件才有 |
| `package.json` 的 `keywords` 含 `dsh-plugin` | 插件惯例标注 |
| 依赖 `@deepseek-ai/schemastery` | DSH 插件 Config 必用 |

修复二选一：

```bash
# a) 补 cordis.patch.yml
touch cordis.patch.yml

# b) 或在 package.json 里声明
#   "dsh": { "bundle": { "patch": "./cordis.patch.yml" } }
```

**确实不是插件**时，用 `--type general` 显式指定即可跳过该告警。

### 7.2 初始化新项目（推荐用脚本）

```bash
bash "$HOME/.dsh/skills/git-release/scripts/init-repo.sh" <仓库名> --lang python|node|rust|go|generic
```

一条命令做四件事：建目录 → `git init -b main` → 配 **local** 身份 → 生成 `.gitignore` → 首次提交。

**为什么用脚本**：普通项目最常见的污染是把 `__pycache__/`、`.venv/`、`target/`、编译产物提交进去。
脚本生成的 `.gitignore` 已覆盖多语言常见项。

### 7.3 版本号：按项目实际，不强制

`release-check.sh` 会自动读版本文件，**读不到不报错**，以 git tag 为准：

| 语言 | 版本来源 |
|---|---|
| Node | `package.json` → `version` |
| Python | `pyproject.toml` 的 `version = "x.y.z"` |
| Rust | `Cargo.toml` 的 `version = "x.y.z"` |
| 通用 | `VERSION` 文件 |
| 都没有 | 纯用 git tag（如 Go 项目） |

tag 建议用 `vX.Y.Z`，但**不强制** —— 若项目用别的格式（如 `2026.12.12`），脚本只校验不重名。

### 7.4 发版

```bash
branch="$(git symbolic-ref --short HEAD)"

git push origin "$branch"          # 1. 推代码
git tag -a "vX.Y.Z" -m "..."       # 2. 注释 tag（不要轻量 tag）
git push origin "vX.Y.Z"           # 3. 单独推 tag
```

**GitHub Release 可选**：普通项目不一定发 Release。
- 需要 → 加 `.github/workflows/release.yml`
- 不需要 → 打到 tag 就结束，属正常

**没有的东西别硬凑**：市场索引、Pages、安装包 tgz 都是插件专属，普通项目不涉及。

### 7.5 汇报格式（简化版）

```text
提交：<sha> <提交信息>
版本：vX.Y.Z（或「仅 tag，无版本文件」）
Tag：vX.Y.Z
Tag commit：<sha>
Release：<链接>（没有就不列这一行）
```

## 八、失败怎么处理

| 报错 | 含义 | 做法 |
|---|---|---|
| `could not read Username` / `Recv failure` / `443 超时` | remote 是 HTTPS，本机走不通 | 改 SSH：`git remote set-url origin git@github.com:...` |
| `Permission denied (publickey)` | SSH key 未加载 | 让用户处理，不要猜密码 |
| `empty ident name` | 没配 git 身份 | 见第一节 |
| `! [rejected]` / `non-fast-forward` | 远端有新提交 | **停下问用户**，不要 force |
| `nothing to commit` | 没有实际改动 | 确认是否真的改过文件 |
| `tag already exists` | 版本号重复 | 换新版本号，不要 `-f` |

抢救已丢失的改动见 `references/recovery.md`（`git reflog` 是第一手段）。

## 九、隐私保护（公开仓库必看）

**推送到公开仓库后信息收不回来** —— 即使后续删除，仍可能被缓存、fork、爬虫抓取。
所以提交前必须检查，而不是泄露后再补救。

### 9.0 本技能的权限边界（先读这条）

**本技能只负责「发现并报告」，不负责「修复」。**

| 本技能能做 | 本技能不能做 |
|---|---|
| 扫描暂存区/文件/历史 | ❌ 删除文件、改代码 |
| 报告泄露的位置与内容 | ❌ 执行 `git restore` / `reset` / 改历史 |
| 给出修复建议 | ❌ 删除仓库、强推、吊销密钥 |
| 返回非零退出码作为信号 | ❌ 阻止你提交（只是建议） |

**流程**：扫描 → **你把报告呈现给用户** → 用户决定 → 你执行修复。

用户明确要求「先提交、隐私问题之后处理」时，**你可以跳过本检查直接提交**。
本技能不构成阻断，只提供信号。

### 9.1 提交前必跑

```bash
bash "$HOME/.dsh/skills/git-release/scripts/privacy-scan.sh"           # 暂存区（默认）
bash "$HOME/.dsh/skills/git-release/scripts/privacy-scan.sh" . --all  # 全部已跟踪文件
```

`preflight.sh` 会自动调用它，并把结果并入体检报告。

**扫描器从不修改仓库** —— 它只读、只输出。修复动作由你执行。

#### 把报告呈现给用户

扫描失败时，按下面格式向用户汇报（**不要自行修改文件**，先让用户决定）：

```text
隐私扫描发现 N 处泄露（未做任何修改）：

| 位置 | 内容 | 级别 | 建议 |
|---|---|---|---|
| <文件>:<行> | <命中的片段> | FAIL/WARN | 改成占位符 / 移出暂存区 / 吊销密钥 |

需要你决定如何处理。可选项：
  1. 我来改代码/文档
  2. 移出暂存区：git restore --staged <文件>
  3. 确认无害，加 privacy-ok 豁免
  4. 用户要求跳过，直接提交
```

### 9.2 四类泄露

| 类别 | 例 | 级别 |
|---|---|---|
| **个人标识** | 账号、真实邮箱、手机号、真实姓名 | 配置后 FAIL |
| **本机环境** | 绝对路径、内网 IP、主机名 | 旧路径 FAIL / 其余 WARN |
| **凭据** | `ghp_…`、`sk-…`、私钥、remote 里的 token | **FAIL** |
| **业务信息** | 私有项目名、内网服务地址 | 人工判断 |

### 9.3 红线

以下是**给你的建议**，不是强制执行的动作：

- 不要把个人账号/邮箱/路径硬编码进要开源的代码
- 不要在 remote URL 里放 token（会写进 `.git/config`）
- 不要在公开仓库提交 `.env`、密钥、私钥
- 需要本机信息时，**通过 `config.local.sh` 注入**，仓库里只留 `config.example.sh` 模板

### 9.4 配置与逻辑分离

本技能自身就是范例：

```
仓库里（公开）              本地（不入库，已 gitignore）
config.example.sh    ←→    config.local.sh
  占位符、默认值              真实账号、真实路径
```

别人克隆后**无需配置**即可用；你本地填上自己的值，检查更精准。
**做任何要开源的脚本/工具时，都该这样分层。**

### 9.5 误报与豁免

扫描器默认排除 `node_modules/`、`vendor/`、`dist/`、`*.min.js` 等第三方代码。

- **行级豁免**：行尾加 `privacy-ok` 注释
- **文件级豁免**：`LICENSE`、`AUTHORS`、`COPYING` 默认放行（版权署名属合理公开）

### 9.5.1 被 `.gitignore` 忽略的目录也是盲区

扫描器只看 **git 状态**，看不到被忽略的文件。但**文件仍在磁盘上**，
一旦有人改了 `.gitignore`、用了 `git add -f`、或把目录打包分享，就会泄露。

常见盲区：

```
docs/archive/        设计过程稿，常含真实内网 IP、主机名
*.local.*            本地配置
备份目录、临时导出   往往含完整环境信息
```

**做法**：把过程稿移入忽略目录前，先确认里面没有真实环境信息；
开源前手动扫一遍：

```bash
# 扫磁盘上被忽略的文本文件
grep -rInE '192\.168\.|10\.[0-9]+\.|/home/|/Users/' docs/archive/ 2>/dev/null
```

### 9.5.2 写示例时用什么地址

示例里的 IP / 域名如果和作者真实环境重合，容易被误判为泄露。**统一用保留地址**：

| 类型 | 该用 | 不要用 |
|---|---|---|
| IPv4 示例 | `192.0.2.1`、`198.51.100.1`、`203.0.113.1`（RFC 5737） | `192.168.1.1`、`10.0.0.1` <!-- privacy-ok 反例示例 --> |
| IPv6 示例 | `2001:db8::1` | 真实地址 |
| 域名示例 | `example.com`、`example.org` | 真实域名 |
| 邮箱示例 | `you@example.com` | 真实邮箱 |
| 主机名示例 | `host-a`、`server-1` | 真实主机名 |

`192.0.2.0/24`、`198.51.100.0/24`、`203.0.113.0/24` 是 IETF 专门留给文档的，
不会出现在真实网络中，因此**不会被扫描器判为内网 IP**。

### 9.6 已经泄露了怎么办

**以下步骤需要用户确认后由你执行，本技能只提供诊断。**

优先级：**先吊销密钥，再清理历史** —— 删文件没用，历史里还在。

```bash
git log --all -S "要查的内容" --oneline   # 确认是否真推上去了
bash scripts/privacy-scan.sh . --history  # 扫历史
```

清理历史属**高风险操作**（会改变所有 commit SHA、需强推、影响协作者），
必须由用户明确同意后，你才能执行。
详见 `references/privacy.md`。

## 十、汇报纪律

- **每次提交/发版成功，都按 §6.4 的固定表格汇报** —— 七项齐全，
  不适用的写「无」并注明原因，**不要省略字段**
- **事实类数字必须现查**：版本号、tag、sha、分支、索引条目，一律先跑
  `state.sh` 或对应命令读出来，**不凭记忆、不接着上文说**（见 §6.0）
- **发版前必须过发布说明隐私检查**（§6.5），并**人工逐行读** Release 正文与 tag 注释
- 推送成功要**回读验证**（`git status` / `git ls-remote`），不能只看命令退出码
- 失败要**如实报告原始报错**，不许说「应该成功了」
- 涉及 force / 改历史 / 删 tag，必须先获得用户明确同意
- 拿不准的数字，**宁可多跑一条命令，也不要猜**

## 参考文件

- `references/pitfalls.md` — 真实踩过的 13 个坑，含报错原文与正确做法
- `references/privacy.md` — 隐私保护：四类泄露、开源自检清单、泄露后怎么清
- `references/release.md` — 发版详解：tag 时序、Pages、市场索引、Actions 触发条件
- `references/recovery.md` — 误操作抢救手册
- `scripts/state.sh` — 打印仓库事实状态（版本 / tag / HEAD / 远端 / 索引），发版前和汇报前必跑
- `scripts/preflight.sh` — 提交前只读体检（含隐私扫描）
- `scripts/privacy-scan.sh` — 隐私扫描（`--staged` 暂存区 / `--all` 全部文件 / `--history` 历史 / `--release` 发布说明）
- `scripts/release-check.sh` — 发版前只读校验（自动识别插件 / 技能 / 普通项目）
- `scripts/init-repo.sh` — 初始化新仓库骨架（建目录、配身份、生成 `.gitignore`、首次提交）
