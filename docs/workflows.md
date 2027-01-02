# 自动化工作流说明

## 工作流一览

| 文件 | 名称 | 触发方式 | 作用 |
|---|---|---|---|
| `sync.yml` | 每周同步上游 | 每周一 03:00 UTC，或手动 | 同步上游源码到临时分支，仅核心文件变更才触发编译 |
| `build.yml` | 编译软件包 | push 到 main，或手动 | 在指定分支上增量编译变更包，产物发布为 pre-release |
| `promote.yml` | 转为正式版 | 编译完成后自动，或手动 | 校验产物，通过则合并临时分支并转正式版，失败则丢弃 |
| `publish-feed.yml` | 发布软件源 | 转正后自动 | 生成签名软件源并发布到 GitHub Pages |

## 核心流程

```
定时触发
   ↓
sync.yml  ──→  同步上游到 sync/<时间戳> 临时分支（不碰 main）
   ↓ 仅有核心变更时
build.yml ──→  在临时分支上增量编译 ──→ 发布为 pre-release
   ↓
promote.yml ─→ 逐个校验产物大小与 tar 结构
   ├─ 通过 ─→ 合并临时分支到 main ─→ 转为正式版 ─→ 删除临时分支 ─→ 发布软件源
   └─ 失败 ─→ 删除临时分支，保持 pre-release，main 与正式版均不变
```

## 关键设计

### 只有核心代码更新才编译

`scripts/changed-packages.sh` 与 `scripts/sync.sh` 均排除文档类文件：

- `*.md`、`*.markdown`、`README*`
- `LICENSE*`、`COPYING*`
- `CHANGELOG*`、`AUTHORS*`、`CONTRIBUTORS*`
- `.gitignore`、`.gitattributes`
- `.github/` 下的配置

因此纯文档更新不会触发编译，也不会产生新的临时分支。

### 未更新的包不再编译

- `build.yml` 的 `plan` 作业调用 `changed-packages.sh`，只输出真正变更的包。
- 编译时逐包执行 `make package/feeds/hih/<包名>/compile`，而非全量 `make`。
- 配合 `actions/cache` 缓存 SDK，实现增量编译。

### 编译成功才合并与转正

采用三阶段验证：

1. **同步阶段**：结果只提交到 `sync/<时间戳>` 临时分支，`main` 不受影响。
2. **编译阶段**：在临时分支上编译，产物发布为 pre-release。
3. **验证阶段**：`promote.yml` 下载产物，逐个检查大小与 tar 归档结构。
   - 全部通过：合并临时分支到 `main`，转为正式版，删除临时分支；
   - 任一异常：删除临时分支，保持预发布状态，`main` 与正式版均不变。

因此编译失败或产物异常时，未验证的上游代码不会进入 `main`，也不会成为正式版。

### 保留最近 3 个正式版

`promote.yml` 末尾只删除正式版（`isPrerelease == false`），保留最近 3 个。
pre-release 不受清理影响，便于排查失败构建。

## 手动触发

```bash
# 同步上游
gh workflow run sync.yml

# 指定包编译
gh workflow run build.yml -f packages="honk cups" -f target=all

# 手动转正指定版本
gh workflow run promote.yml -f tag=v2027.01.02-abc1234
```

## 首次运行注意

1. **仓库权限**：Settings → Actions → General → Workflow permissions 需设为
   Read and write permissions，否则无法创建 Release、推送提交。
2. **签名私钥**：已在 Settings → Secrets → Actions 配置 `HIH_SIGNING_KEY`。
   若更换密钥，需同步更新该 Secret 与仓库中的公钥文件。
3. **GitHub Pages**：软件源发布依赖 Pages，需在 Settings → Pages 中将
   Source 设为 gh-pages 分支。
4. **SDK 名称**：`build.yml` 中 `aarch64_generic` 与 `aarch64_cortex-a53` 共用
   `armsr/armv8` 路径。若与实际文件名不符，首次运行会报错，按提示调整即可。
5. **定时任务**：GitHub cron 在仓库 60 天无活动后会暂停，需手动重新启用。

## 软件源使用

设备端配置（OpenWrt 25.12 及以上，apk v3）：

```bash
wget -O /etc/apk/keys/hih.pub \
  https://h-i-h.github.io/Openwrt-Packages-HiH/hih-key.pub

echo "https://h-i-h.github.io/Openwrt-Packages-HiH/x86_64/packages.adb" \
  >> /etc/apk/repositories

apk update
apk add honk
```

编译前使用：

```bash
echo "src-git hih https://github.com/H-i-H/Openwrt-Packages-HiH.git" >> feeds.conf.default
./scripts/feeds update hih
./scripts/feeds install -a -p hih
```
