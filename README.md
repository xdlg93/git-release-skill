# git-release

一个给 AI agent 用的 git 技能：把真实踩过的 git 坑，变成 agent 每次动手前必须执行的检查。

**不绑定特定 agent** —— Claude Code、Cursor、Codex、DSH 等都能用。脚本只依赖 bash + git + node。

## 它解决什么问题

Agent 做 git 操作时反复出同一类事故：

- 想「撤销一个文件的改动」，顺手 `git checkout client.js`，**把整个未提交的工作丢了**
- 为了「回到上一个版本」，`git reset --hard` + 删远端 tag + force push，历史彻底乱掉
- 发版时 tag 和 `release.yml` 同批推送，**GitHub Release 静默丢失**
- 工作流只写 `main`，仓库默认分支却是 `master`，触发路径从未生效
- 没配 `user.name`/`user.email`，`fatal: empty ident name`
- remote 用 HTTPS，`Recv failure` / 443 超时

这些都不是理论问题，每一条都有本机的真实事故记录，详见 [`references/pitfalls.md`](references/pitfalls.md)。

## 它怎么工作

**不是靠文档让人记住，而是靠脚本拦住。**

```
skills/git-release/
├── SKILL.md              主流程 + 8 条红线
├── references/
│   ├── pitfalls.md       13 个真实坑，含报错原文
│   ├── privacy.md        隐私保护（四类泄露 / 开源自检 / 泄露后清理）
│   ├── release.md        发版详解（tag 时序 / Pages / 市场索引）
│   └── recovery.md       误操作抢救手册
└── scripts/
    ├── state.sh          打印仓库事实状态（版本/tag/HEAD/远端/索引）
    ├── preflight.sh      提交前只读体检（多语言构建产物 + 隐私扫描）
    ├── privacy-scan.sh   隐私扫描（暂存区 / 全部文件 / 历史）
    ├── release-check.sh  发版前只读校验（自动识别插件 / 技能 / 普通项目）
    └── init-repo.sh      初始化新仓库骨架
```

`preflight.sh` 与 `release-check.sh` **只读、绝不修改仓库**，输出报告和退出码。
`init-repo.sh` 会创建目录并首次提交（这是它的用途）。

### preflight.sh 检查项

| 检查 | 为什么 |
|---|---|
| 是否 git 仓库 | 防止在错误目录操作 |
| 当前分支（不硬编码 main/master） | 本机两种分支名都在用 |
| git 身份是否配置 | 否则 `empty ident name` |
| remote 是否 SSH | HTTPS 在本机走不通 |
| 工作区是否脏 | 提醒切勿 checkout/reset --hard |
| 未解决冲突 | 带着冲突提交会留下标记 |
| 暂存区是否有 `.env`/key | 防止密钥进仓库 |
| 暂存区是否有已废弃的旧路径 | 迁移过家目录后旧路径会失效（可配置，见「本地配置」） |
| 暂存区是否有 `node_modules`/构建产物 | 防止垃圾入库 |
| 已跟踪文件里的历史敏感文件 | 历史遗留需人工处理 |
| 与远端同步状态 | 落后时提示推送可能被拒 |

### release-check.sh 检查项

版本号与 tag 是否一致、CHANGELOG 段落是否存在且非空、tag 是否重复（本地+远端）、工作区是否干净、`release.yml` 是否监听 tag、**`release.yml` 是否已在远端默认分支上**（这一项专门防 Release 丢失）、市场索引脚本与 digest 校验、`.tgz` ignore 冲突。

## 安装

### 方式 A：软链接（推荐，单一事实源）

```bash
git clone <本仓库地址>
ln -s "$PWD/git-release-skill" ~/.dsh/skills/git-release
chmod +x git-release-skill/scripts/*.sh
```

改仓库源码 = 改技能，**立即生效**，不用同步。

> 代价：在 DSH 界面里点开 `SKILL.md` 会提示「不是普通文件」（预览用 `lstat`，拒绝软链接）。
> 不影响加载 —— skill 读取走 `realpath`，软链接能正常解析。

### 方式 B：复制（界面可预览）

```bash
git clone <本仓库地址>
cp -r git-release-skill ~/.dsh/skills/git-release
chmod +x ~/.dsh/skills/git-release/scripts/*.sh
```

代价：改完仓库要记得重新 `cp`，否则技能目录是旧版。

### 方式 C：只给某个工作区

```bash
cp -r git-release-skill <工作区>/.dsh/skills/git-release
```

### 其他 agent

本技能不绑定 DSH，Claude Code、Cursor、Codex 等同样可用。把仓库放进对应 agent 的 skills 目录即可
（很多 agent 也认 `~/.agents/skills/`）。脚本只依赖 bash + git + node，与宿主无关。

## 用法

Agent 在你说「提交 git」「打 tag」「发版」「更新市场索引」时会自动加载本技能，先跑体检再动手。

也可以手动跑：

```bash
# 发版前 / 汇报前：先读实际状态，别凭记忆
bash ~/.dsh/skills/git-release/scripts/state.sh

# 提交前
bash ~/.dsh/skills/git-release/scripts/preflight.sh .

# 发版前
bash ~/.dsh/skills/git-release/scripts/release-check.sh v1.2.3

# 初始化新仓库（普通代码项目）
bash ~/.dsh/skills/git-release/scripts/init-repo.sh my-tool --lang python

# 隐私扫描（提交前 / 开源自检 / 查历史）
bash ~/.dsh/skills/git-release/scripts/privacy-scan.sh
bash ~/.dsh/skills/git-release/scripts/privacy-scan.sh . --all
bash ~/.dsh/skills/git-release/scripts/privacy-scan.sh . --history

# 发版前：发布说明隐私（Release 正文 / tag 注释 / CHANGELOG）
bash ~/.dsh/skills/git-release/scripts/privacy-scan.sh . --release v1.2.3
```

## 隐私保护

推到公开仓库后信息**收不回来**。本技能会在提交时自动扫描四类泄露。

> **只报告，不修改**：扫描器只读、只输出诊断。删除文件、改代码、移出暂存区、
> 改历史等动作由**调用本技能的 agent 在用户确认后**执行；用户要求跳过时可直接提交。
> 本技能不构成阻断，只提供信号。

| 类别 | 例 | 级别 |
|---|---|---|
| 个人标识 | 账号、真实邮箱、手机号 | 配置后 FAIL |
| 本机环境 | 绝对路径、内网 IP | 旧路径 FAIL / 其余 WARN |
| 凭据 | `ghp_…`、`sk-…`、私钥、remote 里的 token | **FAIL** |
| 业务信息 | 私有项目名、内网地址 | 人工判断 |

**发布说明单独检查**：Release 正文 / tag 注释 / CHANGELOG 会永久公开，
但代码扫描看不到它们。`--release` 模式额外拦截：

| 检查 | 级别 |
|---|---|
| 服务商 / 云厂商名（Vultr、DigitalOcean、阿里云…） | FAIL |
| 公网 IPv4 | FAIL |
| 具体 key 文件名（`id_ed25519_vultr`） | FAIL |
| 真实域名 / 具体设施规模 | WARN |

`release-check.sh` 已接为阻断项 3b；**自动通过后仍须人工逐行读**。

扫描器默认排除 `node_modules/` 等第三方代码；支持 `privacy-ok` 行级豁免与 `LICENSE` 文件级豁免。
详见 [references/privacy.md](references/privacy.md)。

## 覆盖三类仓库

| 类型 | 识别依据 | 发版要求 |
|---|---|---|
| **DSH 插件** | `cordis.patch.yml` 或 `package.json` 的 `dsh` 字段 | tag + Release + 市场索引 + Pages |
| **技能仓库** | 根目录 `SKILL.md` | tag；`package.json` 与 CHANGELOG 可选 |
| **普通代码项目** | 以上都不是 | tag（注释 tag）；Release 可选 |

`release-check.sh` 自动判断类型，只检查该类型适用的项。也可用 `--type plugin\|skill\|general` 显式指定。

## 怎么说才不歧义

「提交」和「发版」是**两件事**，用词分清即可：

| 你说 | 会做什么 |
|---|---|
| **「提交」**「提交代码」「只提交」 | commit + push，**不发版**，版本号不变 |
| **「发版」**「提交并发版」 | commit + 升版本 + tag + Release + 市场索引 |
| **「推到新仓库」** | 首次推送（会先请你去 GitHub 建空仓库） |
| **「体检」** | 只跑检查，不动仓库 |

说了模糊的（如「提交 git」「同步一下」），agent 会**先问一句**再动手，不会猜。

## 一条通用原则：事实必须现查

版本号、tag、commit sha、索引条目这些**会变的数字**，一律先读文件再引用。

> 会话上文里的读数只在那一刻有效 —— 另一个会话可能已经发过版。

```bash
bash ~/.dsh/skills/git-release/scripts/state.sh
```

## 核心红线

| 禁止 | 原因 |
|---|---|
| `git checkout <file>` / `git checkout -- .` | 静默丢弃未提交改动，无回收站 |
| `git reset --hard` | 同上，且改写分支指针 |
| `git clean -fd` | 删除未跟踪文件 |
| `git add -A` / `git add .` | 会带进 `.env`、日志、构建产物 |
| 对已存在的 tag 再 `git tag -a` | `fatal: tag already exists` |
| `git push --force` | 除非用户明确同意 |

## 环境假设

脚本本身**不含任何个人账号或路径**，全部通过 `config.local.sh` 注入：

```bash
cp config.example.sh config.local.sh   # 按自己的环境修改
```

| 变量 | 用途 | 不设时 |
|---|---|---|
| `GIT_RELEASE_USER_NAME` / `_EMAIL` | 新建仓库时写入的身份 | 报错时给通用提示 |
| `GIT_RELEASE_WORKSPACE` | 代码仓库根目录 | `$HOME/work` |
| `GIT_RELEASE_LEGACY_PATHS` | 要拦截的废弃路径 | 跳过该检查 |
| `GIT_RELEASE_PAGES_OWNER` | GitHub Pages 用户名 | 用 `<owner>` 占位 |
| `GIT_RELEASE_PRIVATE_TERMS` | 要拦截的自己的账号/邮箱 | 跳过精准匹配 |
| `GIT_RELEASE_PRIVACY_STRICT` | 通用个人信息是否算泄露 | 只警告 |

**不创建该文件也能用** —— 通用检查全部生效，本机专属项用默认值或跳过。

此外，本技能基于真实踩坑经历写成，部分约定是**经验选择**而非强制规范：

- 建议 remote 用 SSH（HTTPS 在某些网络下不稳定）
- 新仓库统一用 `main`；历史仓库 `main`/`master` 混用则保持原样
- 无 `gh` CLI 时，Release 交给 GitHub Actions 发布

其他 agent 使用时，把仓库放进对应 agent 的 skills 目录即可；`references/release.md` 里
DSH 插件市场索引那几节可以直接忽略。

## License

MIT
