# 隐私保护

提交到公开仓库前，确保没有把个人或敏感信息带进去。**一旦推送到公开仓库，信息就收不回来了** —— 即使后续删除，仍可能被缓存、fork、爬虫抓取。

> **权限边界**：脚本只负责**扫描与报告**，不执行任何修复。
> 删除文件、改代码、移出暂存区、改历史、删仓库等动作，由**加载本技能的 agent 在用户确认后**执行。
> 用户要求跳过时，可以直接提交，本检查不构成阻断。

---

## 一、四类泄露

### 1. 个人标识

| 形态 | 例 |
|---|---|
| GitHub 用户名 | 代码里写死自己的账号 |
| 邮箱 | 真实邮箱（非 noreply） |
| 手机号 | `13812345678` <!-- privacy-ok 形态示例 --> |
| 真实姓名 | 注释里的署名 |

**为什么危险**：可被关联到你所有公开仓库、社交账号，用于社工攻击。

### 2. 本机环境

| 形态 | 例 |
|---|---|
| 绝对路径 | `/mnt/sda/xxx/...`、`/Users/xxx/...`、`C:\Users\xxx\...` |
| 内网 IP | `192.168.x.x`、`10.x.x.x`、`172.16-31.x.x` |
| 主机名 | `ps-G7466-M6` |
| 目录结构 | 暴露你的项目组织方式 |

**为什么危险**：泄露网络拓扑、设备型号、工作习惯。

### 3. 凭据

| 形态 | 例 |
|---|---|
| GitHub token | `ghp_...`、`github_pat_...` <!-- privacy-ok 形态示例 --> |
| API key | `sk-...`、`AKIA...` <!-- privacy-ok 形态示例 --> |
| 私钥 | `-----BEGIN PRIVATE KEY-----` <!-- privacy-ok 形态示例 --> |
| remote 里的凭据 | `https://user:token@github.com/...` <!-- privacy-ok 形态示例 --> |

**为什么危险**：直接可被利用，等同于交出账号。

### 4. 业务信息

| 形态 | 例 |
|---|---|
| 私有项目名 | 代码里引用未公开的仓库名 |
| 内部服务地址 | 内网域名、端口 |
| 客户/合作方名称 | 注释里的具体机构 |

---

## 二、扫描器怎么用

```bash
# 提交前（默认，只扫暂存区）
bash scripts/privacy-scan.sh

# 定期体检（扫全部已跟踪文件）
bash scripts/privacy-scan.sh . --all

# 开源前（扫全部历史提交，慢）
bash scripts/privacy-scan.sh . --history
```

`preflight.sh` 已自动调用精简版，**提交时必过**。

### 分级

| 级别 | 含义 | 处理 |
|---|---|---|
| **FAIL** | 确定泄露 | 报告给用户，由用户决定是否处理 |
| **WARN** | 疑似，需人判断 | 确认无害后可豁免 |

### 豁免

**行级**：行尾加注释

```markdown
邮箱示例：someone@example.com  <!-- privacy-ok -->
```

**文件级**：`LICENSE`、`AUTHORS`、`COPYING` 默认豁免（版权署名属合理公开）。
可在 `config.local.sh` 用 `GIT_RELEASE_PRIVACY_ALLOW_FILES` 调整。

---

## 二点五、两个盲区

### 被 `.gitignore` 忽略的目录

扫描器只看 git 状态，**看不到被忽略的文件**，但文件仍在磁盘上。
一旦改了 `.gitignore`、用了 `git add -f`、或把目录打包分享，就会泄露。

常见盲区：`docs/archive/`（设计过程稿，常含真实内网 IP）、`*.local.*`、备份与临时导出目录。

```bash
# 开源前手动扫一遍磁盘上的忽略目录
grep -rInE '192\.168\.|10\.[0-9]+\.|/home/|/Users/' docs/archive/ 2>/dev/null
```

### 示例地址与真实环境重合

写文档/代码示例时，如果 IP 恰好是作者的网段，容易被误判为泄露。**统一用保留地址**：

| 类型 | 该用 | 不要用 |
|---|---|---|
| IPv4 | `192.0.2.1`、`198.51.100.1`、`203.0.113.1`（RFC 5737） | `192.168.1.1`、`10.0.0.1` <!-- privacy-ok 反例示例 --> |
| IPv6 | `2001:db8::1` | 真实地址 |
| 域名 | `example.com` | 真实域名 |
| 邮箱 | `you@example.com` | 真实邮箱 |

RFC 5737 的 `192.0.2.0/24`、`198.51.100.0/24`、`203.0.113.0/24` 专为文档保留，
不会出现在真实网络，扫描器也不会误判。

## 二点八、发布说明：最容易被忽略的泄露面

Release 正文、tag 注释、CHANGELOG 段落**会永久公开**在 GitHub 上，
但普通代码扫描看不到它们 —— 那里写的不是代码，是给人看的描述。

### 真实事故

某次发版的 Release 正文写了：

```text
A real Vultr host was connected with id_ed25519_vultr after the
correct public key was added.
```

一句话泄露三样：

| 泄露项 | 后果 |
|---|---|
| `Vultr` | 暴露 VPS 服务商 |
| `id_ed25519_vultr` | 暴露密钥命名习惯与环境映射 |
| 「real host」上下文 | 暴露有真实主机在验证、规模线索 |

`privacy-scan.sh --staged` **全部漏过**，因为它只匹配账号/邮箱/token/私钥/内网 IP。

### 检查

```bash
bash scripts/privacy-scan.sh . --release vX.Y.Z
```

扫三个来源：`docs/releases/vX.Y.Z.md`、`CHANGELOG.md` 的该版本段落、tag 注释。

| # | 检查 | 级别 |
|---|---|---|
| R1 | 服务商 / 云厂商名（Vultr、DigitalOcean、Linode、Hetzner、阿里云、腾讯云、EC2、Azure…） | **FAIL** |
| R2 | 公网 IPv4（内网与 RFC 5737 保留段放行） | **FAIL** |
| R3 | 具体 key 文件名带后缀（`id_ed25519_vultr`） | **FAIL** |
| R4 | 真实域名（非 example/github 等公共域） | WARN |
| R5 | 具体设施 / 规模（「生产环境」「3 台服务器」） | WARN |

`release-check.sh` 已接为阻断项 3b。

### 允许的说法

| ❌ | ✅ |
|---|---|
| A real Vultr host was connected… | Verified on a real host |
| 用 `id_ed25519_vultr` 登录 | 用私钥登录 |
| 在 144.202.101.217 上测试 | 在真实主机上测试 |
| 在 3 台生产服务器验证 | 已在多台主机验证 |

### 自动扫描通过 ≠ 可以发布

脚本只能匹配已知模式。**必须人工逐行读**：

```bash
cat docs/releases/vX.Y.Z.md
git tag -l --format='%(contents)' "vX.Y.Z"
sed -n '/^## X.Y.Z$/,/^## /p' CHANGELOG.md
```

每句问自己：**这句话会不会告诉别人我用什么服务商、哪台机器、怎么配置的？**

### 已泄露的处置顺序

1. **先止血**：GitHub 网页直接编辑 Release 正文；重打 tag 注释
2. **再清历史**：`git filter-repo` 或重建历史（需用户明确同意）
3. **看密钥**：只泄露文件名通常不必换；私钥可能泄露则**立刻吊销**

注意：Release 正文和 tag 是**两处独立内容**，只改一处不够。

## 三、误报从哪来

扫描器**默认排除**第三方代码，否则误报会淹没真实问题：

```
node_modules/  vendor/  .git/  dist/  build/  target/
.venv/  venv/  __pycache__/
*.min.js  *.min.css
图片/字体/压缩包/锁文件
```

**实测**：某依赖包 `asn1` 里有作者邮箱，若不排除，每次扫描都会报。

---

## 四、开源前自检清单

```
□ 无个人账号/邮箱/手机号/真实姓名
□ 无本机绝对路径与内网 IP
□ 无密钥/token/私钥
□ remote 是 SSH 且不带凭据
□ .gitignore 覆盖 .env / 密钥 / 日志 / 构建产物
□ config.local.sh 之类本地配置已忽略
□ 历史提交里也没有（跑 --history）
```

---

## 五、配置与逻辑分离（本技能的做法）

本技能自身就是范例：

```
仓库里（公开）              本地（不入库）
config.example.sh    ←→    config.local.sh
  占位符、默认值              真实账号、真实路径
```

**为什么这样设计**：

- 别人克隆后**无需配置**即可用（默认值合理）
- 你本地填上自己的值，检查更精准
- 仓库里永远没有个人信息

**做任何要开源的脚本/工具时，都该这样分层。**

---

## 六、已经泄露了怎么办

### 1. 先止损（提示用户执行）

**改密钥 > 删文件**。文件删了历史里还在，密钥吊销才是真止损。

- token/key → **提示用户**去平台吊销并重新生成（agent 不应代持凭据）
- 密码 → **提示用户**立刻改

### 2. 判断影响范围

```bash
# 看是否真的推上去了
git log --all -S "要查的内容" --oneline

# 扫历史
bash scripts/privacy-scan.sh . --history
```

### 3. 清理历史

**只能改历史，不能靠新提交删除**。工具：`git filter-repo`（推荐）或 BFG。

```bash
# 安装
uv tool install git-filter-repo

# 替换敏感词（准备 replace.txt：旧内容==>新内容）
git filter-repo --replace-text replace.txt

# 强推
git push --force --all
git push --force --tags
```

### 4. 注意

- **强推会影响所有协作者**，需提前通知
- 已 fork 的仓库仍保留旧历史
- GitHub 可能缓存旧 commit（可申请清理）

### 5. 最彻底：重建历史（高风险，需用户明确同意）

仓库很新、提交不多时，**直接删 `.git` 重建**比 filter-repo 更干净。
这会丢失全部历史，**必须用户确认后由 agent 执行**：

```bash
# 先备份！
cp -a <repo> <repo>-backup-$(date +%Y%m%d)

rm -rf .git
git init -b main
git config --local user.name "你的名字"
git config --local user.email "你的邮箱"
git add <逐个指定文件，不要 -A>
git commit -m "..."
git remote add origin git@github.com:<user>/<repo>.git
git push --force origin main
```

本技能仓库就用过这个方案：7 个提交含个人信息 → 重建为 1 个干净提交。

---

## 七、常见误区

| 误区 | 事实 |
|---|---|
| 「删掉文件就没事了」 | 历史里还在，`git log -p` 能查到 |
| 「私有仓库不怕」 | 以后转公开、或加协作者，就泄露了 |
| 「没人会看我的仓库」 | 爬虫持续扫描 GitHub 公开仓库找密钥 |
| 「用 `.gitignore` 就够了」 | 只防新文件，防不住已经 `git add` 的 |
| 「noreply 邮箱也一样」 | `@users.noreply.github.com` 是**设计上公开**的，安全 |
