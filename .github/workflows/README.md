# 自动化工作流说明

本目录包含三个协同工作的工作流，实现"每周同步上游 → 仅编译变更包 → 验证通过后转为正式版"的完整流程。

## 工作流一览

| 文件 | 名称 | 触发方式 | 作用 |
|---|---|---|---|
| `sync.yml` | 每周同步上游 | 每周一 03:00 UTC 定时，或手动 | 检查上游更新，仅核心文件变更才触发编译 |
| `build.yml` | 编译软件包 | push 到 main，或手动 | 判定变更包，逐包编译，产物发布为 pre-release |
| `promote.yml` | 转为正式版 | 编译完成后自动，或手动 | 验证产物结构，通过则转正式版，否则保持预发布 |

## 核心设计

### 1. 只有核心代码更新才编译

`scripts/changed-packages.sh` 按 git 变更范围判定需编译的包，并排除以下文档类文件：

- `*.md`、`*.markdown`、`README*`
- `LICENSE*`、`COPYING*`
- `CHANGELOG*`、`AUTHORS*`、`CONTRIBUTORS*`
- `.gitignore`、`.gitattributes`
- `.github/` 下的配置

`sync.sh` 的变更检测同样排除这些文件，因此纯文档更新不会触发编译。

### 2. 未更新的包不再编译

- `build.yml` 的 `plan` 作业调用 `changed-packages.sh`，只输出真正变更的包。
- 编译时逐包执行 `make package/feeds/hih/包名/compile`，而非全量 `make`，配合 `actions/cache` 缓存 SDK，实现增量编译。

### 3. 编译成功才转正式版

采用 pre-release 到 release 的两阶段机制：

1. `build.yml` 编译成功后，产物以 pre-release 发布。
2. `promote.yml` 在编译工作流完成后自动运行：
   - 编译工作流结论非 success 时，不转正，在 Release 说明中标注原因；
   - 逐个下载产物，检查大小与 tar 归档结构；
   - 全部通过则执行 gh release edit --prerelease=false 转为正式版；
   - 任一产物异常则保持预发布，说明中标注失败原因。

因此编译失败或产物异常时，绝不会转为正式版。

### 4. 保留最近 3 个正式版

`promote.yml` 末尾的清理步骤只删除正式版，保留最近 3 个。pre-release 不受清理影响，便于排查失败构建。

## 手动触发

同步上游：

    gh workflow run sync.yml

指定包编译：

    gh workflow run build.yml -f packages="honk cups" -f target=all

手动转正指定版本：

    gh workflow run promote.yml -f tag=v2027.01.02-abc1234

## 本地验证

查看哪些包需要编译：

    ./scripts/changed-packages.sh HEAD^..HEAD

全量同步上游：

    ./scripts/sync.sh

生成 BTF：

    ./scripts/gen-vmlinux-btf.sh

## 首次运行注意

1. 需在仓库 Settings → Actions → General 中，把 Workflow permissions 设为 Read and write permissions，否则无法创建 Release 与推送提交。
2. 首次运行时 SDK 缓存为空，需下载约 200 MB，耗时约 3 分钟；后续运行会复用缓存。
3. `sync.yml` 的定时任务在仓库 60 天无活动后会自动暂停，需在 Actions 页面手动重新启用。
