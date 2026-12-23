# 本机真实踩过的 git 坑

每条都来自工作区历史会话或仓库里的 `RELEASING.md`，不是推测。报错原文照抄，方便对号入座。

---

## 坑 1：`git checkout <file>` 静默丢弃未提交改动 ⚠️ 最严重

**后果**：丢过整个 `client.js` 的改动，重建花了很长时间。

**实测**：文件内容为 `MODIFIED-NOT-COMMITTED` 时执行 `git checkout f.txt`，文件立刻变回 HEAD 版本，**没有任何确认提示、没有回收站**。

**根因**：agent 想「撤销某个文件的改动」，顺手用了 `checkout`，没意识到工作区还有别的未保存内容。

**正确做法**：
- 想撤销 → 先 `git stash push -m "描述"`，需要时 `git stash pop`
- 想看清差异 → `git diff <file>`
- 任何情况下都**不要**用 `git checkout <file>` / `git checkout -- .`

**报错特征**：不会报错。这正是它危险的地方。

---

## 坑 2：`git reset --hard` + 删远端 tag + force push

**后果**：`! [remote rejected] ... (failed)`，main 与 tag 关系错乱，需要回退到 0.1.0 全部重来。

**当时发生了什么**（一个 agent preset 仓库）：
```
git checkout -q main
git reset --hard -q v0.1.0
git clean -fdq -e node_modules
git push -q --force origin v0.1.0
git push -q --force-with-lease origin main     # ← 这里出问题
git push --force origin "$sha:refs/heads/main" # 补救
for t in v0.1.1 v0.1.2 v0.1.4; do git push origin :refs/tags/$t; done  # 删远端 tag
```

**根因**：先推了 tag，导致本地 remote-tracking 引用被刷新，随后 `--force-with-lease` 的「预期值」与远端实际不一致，push 被拒；再叠加删 tag，历史彻底乱掉。

**正确做法**：
- 要回退历史，先**停下跟用户确认**
- 真要改历史：`git push --force-with-lease` **单独一条命令执行**，不要和其他 git 命令串在同一个 `&&` 链里
- 删 tag 是危险动作，必须单独确认

---

## 坑 3：`release.yml` 与首个 tag 同批推送 → Release 丢失

**后果**：`v0.0.1` 的 GitHub Release **从未生成**。

**根因**：GitHub 只在「tag 指向的 commit 里，工作流文件已存在于默认分支」时才触发 tag 推送。如果 `release.yml` 和第一个 tag 在同一次推送里首次出现，**那次 tag 不会触发工作流**。

**正确做法**：
1. 先推代码（含 `release.yml`），确认工作流已在默认分支上
2. **再单独**推 tag
3. 若已丢：在 Actions 页面手动 Run workflow，填上缺失的 tag

`release-check.sh` 的第 8 项会检查这个前提。

---

## 坑 4：打包脚本误覆盖旧版 tarball

**后果**：`0.0.2` 发版时，`0.0.1.tgz` 被删。

**根因**：`pack-release.mjs` 早期用 `endsWith('.tgz')` 兜底匹配产物，pnpm 输出名与目标名不一致时，误拿上一版的包去 rename。

**正确做法**：打包前后各扫一次目录，**只接受本次新增的文件**，找不到就报错而不是猜。旧包丢了用 `git checkout docs/pkg/<旧包>` 恢复（这是坑 1 的例外：恢复已跟踪文件是安全的）。

---

## 坑 5：工作流只写 `main`，仓库默认分支却是 `master`

**后果**：「改 notes 刷新 Release」这条触发路径**从未生效**。

**根因**：同一台机器上的仓库 `main`/`master` 混用 —— 早期建的仓库用 `master`，
后来的用 `main`，一旦在命令或工作流里硬编码分支名就会失效。

**正确做法**：
- 命令里一律 `$(git symbolic-ref --short HEAD)`
- 工作流里 `branches:` 同时列出 `main` 和 `master`
- **新仓库统一用 `main`**；历史仓库不动

---

## 坑 6：没有全局 git 身份

**报错原文**：
```
Author identity unknown
fatal: empty ident name (for <xdl@ps.ps>) not allowed
```

**根因**：本机**全局** `git config` 里只有 `safe.directory` 和 `credential.helper`，
没有 `user.name` / `user.email`。老仓库能正常提交，是因为它们各自在**仓库内**配了 local 身份；
新建仓库没有 local、全局又为空，就撞上这个错误。

**正确做法**（只配 local，不要配 global）：
```bash
git config --local user.name  "你的名字"
git config --local user.email "你的邮箱"
```

**为什么不用 `--global`**：本机有意让全局保持为空，使每个仓库的身份显式可见、可审计，
避免某个仓库悄悄继承一个不对的身份。git 的查找顺序是 `local` → `global` → `system`，
仓库内配了就足够（已实测：全局为空、只有 local 时提交正常）。

**代价**：每个新仓库都要配一次，漏配就报错 —— `preflight.sh` 第 3 项会拦住。

---

## 坑 7：用 HTTPS 地址推送 → 网络层失败

**报错原文**（三种都出现过）：
```
fatal: could not read Username for 'https://github.com': No such device or address
fatal: unable to access '...': Recv failure: Connection was reset
fatal: unable to access '...': Failed to connect to github.com port 443 after 21092 ms
fatal: unable to access '...': GnuTLS recv error (-110): The TLS connection was non-properly terminated.
```

**根因**：本机走 HTTPS 访问 GitHub 不稳定；且无交互终端时无法输入账号密码。

**正确做法**：一律用 SSH。
```bash
git remote set-url origin git@github.com:<user>/<repo>.git
ssh -T git@github.com     # 应返回 Hi <你的用户名>!
```

本机 SSH key 已配置好（`~/.ssh/id_ed25519`），验证通过。

---

## 坑 8：本机没有 `gh` CLI

**后果**：不能本地 `gh release create`，Release 必须交给 GitHub Actions。

**正确做法**：
- Release 正文由工作流从 `CHANGELOG.md` 提取（`scripts/release-notes.mjs`）
- 本地只负责打 tag 并推送
- 想确认 Release 是否建出，用 Actions 页面或 `curl` 查 API

---

## 坑 9：在运行时目录 `~/.dsh/skills/` 里 `git init`

**后果**：仓库与「已安装的技能」混在一起，职责混乱，且运行时目录可能被备份/清理任务破坏。

**当时发生了什么**：为 git-release 技能建仓库时，直接在 `~/.dsh/skills/git-release/` 里 `git init`，
违反了本机约定 —— **所有仓库都在工作区目录下**。

**根因**：把「技能目录」当成了「项目目录」。技能目录是**运行时入口**，不是**开发源**。

**正确做法**：

```
$GIT_RELEASE_WORKSPACE/<仓库名>/       ← git 仓库（唯一事实源）
              ↑ 软链接
~/.dsh/skills/<skill-name>               ← 运行时入口（无 .git）
```

```bash
ln -s "$GIT_RELEASE_WORKSPACE/<仓库名>" ~/.dsh/skills/<skill-name>
```

- 工作区里 `git init`，在**那里**提交和推送
- 技能目录用**软链接**指向仓库，改源码立即生效，不需要同步
- **永远不要**在 `~/.dsh/` 下任何位置建 git 仓库

**软链接会不会影响加载？不会。** 这是两个不同模块：

| 用途 | 读取方式 | 软链接结果 |
|---|---|---|
| 文档预览（`workspace-files`） | `lstat` | ❌ 拒绝，「不是普通文件」 |
| skill 加载（`skill-filesystem`） | `realpath` + `readFile` | ✅ 正常 |

所以技能目录用软链接：**能正常加载**，只是界面里点开 `SKILL.md` 看不了内容。
这正是「文档别名用 `cp` 不用 `ln -s`」这条规则的**例外** —— 那条规则针对文档预览，不针对 skill 加载。

**检查**：`preflight.sh` 第 1b 项会检测仓库根目录，落在 `$HOME/.dsh` 下直接 FAIL 并给出迁移命令。

---

## 坑 10：把个人账号/路径写进要开源的代码

**后果**：本技能第一版发布时，仓库里有 20 处 GitHub 用户名、22 处本机绝对路径、70 处私有仓库名。
虽然当时还没人 fork，但**如果晚一步发现，就收不回来了**。

**当时发生了什么**：写脚本时把「本机事实」和「通用规则」混在一起 ——
`git config --local user.name "<自己的账号>"`、`WORKSPACE="<本机绝对路径>"` 直接写死在代码里。
这些对使用者毫无用处，却暴露了作者的全部环境。

**根因**：没有区分「公开仓库里该有什么」和「本地该有什么」。

**正确做法**：**配置与逻辑分离**

```
仓库里（公开）              本地（不入库）
config.example.sh    ←→    config.local.sh
  占位符、默认值              真实账号、真实路径
```

```bash
# 脚本里读配置，带合理默认值
[ -f config.local.sh ] && . config.local.sh
WORKSPACE="${GIT_RELEASE_WORKSPACE:-$HOME/work}"
```

- 别人克隆后**无需配置**即可用
- 仓库里永远没有个人信息
- `.gitignore` 加上 `config.local.sh`

**检查**：`privacy-scan.sh` 会扫暂存区与全部文件；`preflight.sh` 提交时自动调用。

**如果已经推上去了**：先吊销密钥，再清理历史。仓库很新时**直接删 `.git` 重建**最彻底
（本仓库就这么做的：7 个提交 → 1 个干净提交）。详见 `references/privacy.md`。

---

## 坑 11：tag 打在 tgz 入库之前 → Release 的 assets 为空

**后果**：Release 页面建出来了，但**没有安装包附件**（`assets: 0`），
只能靠改 notes 再触发一次工作流补救。

**当时发生了什么**（一次真实的首发）：

```
13:57:50  01d9def  feat: 插件代码
14:03:47  3b86a87  chore: 加发版脚手架        ← tag v0.1.0 打在这里
14:06:55  cc51438  chore: 发布市场索引（含 tgz）← 安装包这时才提交
```

`release.yml` 的逻辑是：

```bash
CANONICAL="<name>-${TAG#v}.tgz"
if [ -f "docs/pkg/${CANONICAL}" ]; then     # ← 在 tag 指向的提交里找
  gh release upload "${TAG}" "docs/pkg/${CANONICAL}" --clobber
fi
```

tag 指向的提交里**根本没有 tgz**，`-f` 判断失败，上传被跳过。

**根因**：按「提交代码 → 打 tag」的常规顺序走，忘了 tgz 也必须在 tag 之前入库。

**正确做法**（仅 **B. notes 文件型**，即 tgz 入库的仓库）：

```bash
node scripts/pack-release.mjs              # ① 打包
git add docs/pkg/<name>-X.Y.Z.tgz ...      # ② 提交 tgz
git commit -m "release: X.Y.Z ..."
git ls-files docs/pkg/<name>-X.Y.Z.tgz     # ③ 确认已入库
git tag -a "vX.Y.Z" -F docs/releases/vX.Y.Z.md   # ④ 再打 tag
git push origin <branch> && git push origin vX.Y.Z
```

**A/C 型不受影响**：它们的 tgz 由 Actions 现场 `npm pack`，不入库。

**检查**：`release-check.sh` 会拦截三种情况 —— 包不存在、包在磁盘未入库、包有未提交改动。

**如果已经踩了**：改 `docs/releases/vX.Y.Z.md` 触发工作流刷新可以补救，
**但前提是 tgz 已在那个 tag 的提交里**；否则只能等下个版本。

---

## 坑 12：版本号凭记忆汇报，与实际不符

**后果**：会话里说「当前是 0.5.6」，实际仓库已经是 0.5.7 ——
中间另一个会话发过版。用户据此判断发版是否成功，会得出错误结论。

**当时发生了什么**：agent 接着会话上文说「还是 0.5.6」，没有重新读文件。
版本号是**可变事实**，会话上文里的读数只在那一刻有效。

**根因**：把「记忆」当成了「事实」。会话上下文不是数据源，文件系统才是。

**正确做法**：**每次发版前、每次汇报前，重新读实际状态**。

```bash
bash "$HOME/.dsh/skills/git-release/scripts/state.sh"
```

或手跑：

```bash
grep '"version"' package.json
git tag --sort=-version:refname | head -5
git log --oneline -3
```

**适用范围**：不只版本号 —— tag 数量、commit sha、分支名、
索引里的条目、已发布版本列表，**凡是会变的数字都要现查**。

**判断标准**：如果这个数字可能被「另一个会话」或「上一次操作」改过，
就必须重新读。

---

## 坑 13：发布说明泄露运营信息（代码扫描扫不到）

**后果**：0.1.10 的 Release 正文公开了服务商、真实主机验证方式、具体 key 文件名。
改历史成本高，且 GitHub 可能已缓存。

**当时写的是什么**：

```text
A real Vultr host was connected with id_ed25519_vultr after the
correct public key was added.
```

**为什么常规扫描没拦住**：`privacy-scan.sh --staged` 只匹配
账号 / 邮箱 / token / 私钥 / 内网 IP。发布说明里写的是**运营描述**，
不是代码里的秘密，所以全部漏过。

**根因**：把「代码隐私」和「发布说明隐私」当成了同一件事。
发布说明是给人读的散文，泄露的是**你用什么、在哪验证**这类元信息。

**正确做法**：发版前跑 `--release` 模式，并**人工逐行读**。

```bash
bash scripts/privacy-scan.sh . --release vX.Y.Z
git tag -l --format='%(contents)' "vX.Y.Z"
```

五类拦截：服务商名 / 公网 IP / 具体 key 文件名（FAIL），
真实域名 / 具体设施规模（WARN）。`release-check.sh` 已接为阻断项 3b。

**改写的经验**：

| ❌ | ✅ |
|---|---|
| A real Vultr host was connected… | Verified on a real host |
| 用 `id_ed25519_vultr` 登录 | 用私钥登录 |
| 在 144.202.101.217 上测试 | 在真实主机上测试 |

**注意**：Release 正文和 tag 注释是**两处独立内容**，只改一处不够。
先改 Release 正文止血，再考虑是否重写历史。

---

## 附：其他已知的脆弱点

| 现象 | 说明 |
|---|---|
| `.gitignore` 含 `*.tgz` 但 `docs/pkg/*.tgz` 被强制跟踪 | 重新 `git add` 时容易漏掉发版包；`release-check.sh` 会提示 |
| `fatal: ... <旧路径>/...: Read-only file system` | 迁移过家目录后旧路径已不存在，不是权限问题 |
| `fatal: not a git repository` | 在错误的目录执行；同名相近的两个目录很容易进错 |
| `git tag -a` 重名 | `fatal: tag 'vX' already exists`，换版本号，不要 `-f` |
| 在 `~/.dsh/skills/` 里 `git init` | 运行时目录不是项目目录，见坑 9 |
