# 误操作抢救手册

按「最可能救回来」的顺序排列。**抢救第一手段永远是 `git reflog`。**

---

## 一、先做这一件事

```bash
git reflog --date=iso | head -30
```

`reflog` 记录了 HEAD 的每一次移动（commit / reset / checkout / rebase / merge），
**即使提交已经「消失」，只要还在 reflog 里就能救回来**（默认保留 90 天）。

---

## 二、误用了 `git checkout <file>` 或 `git reset --hard`，丢了未提交改动

**结论：未提交的改动几乎无法恢复。**

原因：这些命令直接覆盖工作区文件，内容从未进入 git 对象库。

**仍可尝试**：
1. 编辑器撤销历史（VS Code：文件右键 → Timeline；JetBrains：Local History）
2. `git stash list` —— 万一之前 stash 过
3. 如果改动曾经 `git add` 过：`git fsck --lost-found` 找 dangling blob
   ```bash
   git fsck --lost-found
   ls .git/lost-found/other/        # 里面是按 blob 存的孤儿对象
   git cat-file -p <blob-sha>       # 逐个看内容
   ```

**所以本技能把这两个命令列为红线。** 预防远比抢救有效。

---

## 三、`git reset --hard` 之后想回到之前

```bash
git reflog                        # 找到 reset 之前那一行
git reset --hard HEAD@{1}         # 回到上一步
# 或指定具体提交
git reset --hard <sha>
```

若 reset 前有未提交改动，这些改动同样救不回来。

---

## 四、提交了但分支被 reset 掉了

```bash
git reflog | grep 'commit:'
git cherry-pick <sha>             # 把那个提交捡回来
```

---

## 五、误删了本地分支

```bash
git reflog                       # 找到该分支最后指向的提交
git branch <分支名> <sha>
```

---

## 六、误删了 tag

**本地删的**：
```bash
git tag -l                       # 确认没了
git reflog | grep 'tag'          # 找 tag 曾经指向的提交
git tag -a vX.Y.Z <sha> -m "vX.Y.Z: 恢复"
```

**远端删的**（本地还有）：
```bash
git push origin vX.Y.Z
```

**本地远端都删了**：只能从 reflog 找 commit 重建 tag。

---

## 七、push 被拒（`! [rejected]` / `non-fast-forward`）

**不要 force。** 先看远端有什么：

```bash
git fetch origin
git log --oneline "origin/$(git symbolic-ref --short HEAD)..HEAD"   # 本地多出来的
git log --oneline "HEAD..origin/$(git symbolic-ref --short HEAD)"   # 远端多出来的
```

然后：
- 远端多出的提交不重要 → **问用户**能否丢弃
- 都重要 → `git pull --rebase origin <branch>`，解决冲突后推送

---

## 八、冲突处理

```bash
git status                        # 看哪些文件冲突
# 手工编辑解决冲突，删掉 <<<<<<< ======= >>>>>>> 标记
git add <解决好的文件>
git rebase --continue             # 或 git merge --continue
```

**中途想放弃**：`git rebase --abort` / `git merge --abort`（这两个是安全的，会回到操作前状态）。

---

## 九、提交信息写错了

```bash
# 还没推
git commit --amend -m "新的信息"

# 已推，且用户同意改历史
git commit --amend -m "新的信息"
git push --force-with-lease origin "$(git symbolic-ref --short HEAD)"
```

---

## 十、误提交了敏感文件（.env / key）

**只删文件不够**，历史里仍有。需要改历史，属于危险操作：

1. **立刻停下，告知用户**
2. 用户应去对应平台**吊销该密钥**（这是最重要的一步）
3. 之后再决定是否用 `git filter-repo` 清理历史

---

## 十一、仓库状态彻底乱了

**保命三步**（不丢任何东西）：

```bash
git branch backup-$(date +%Y%m%d-%H%M%S)   # 给当前状态打个保险
git status
git log --oneline -10
```

有了 backup 分支，后续怎么折腾都能回来。

---

## 通用原则

| 原则 | 说明 |
|---|---|
| 先 reflog | 90% 的「丢了」都能从 reflog 找回来 |
| 先备份再折腾 | `git branch backup-xxx` 成本极低 |
| 不 force | 除非用户明确同意 |
| 不确定就停 | 问用户，比猜着做安全 |
| 抢救完验证 | `git status` + `git log` + 跑测试，确认状态正确 |
