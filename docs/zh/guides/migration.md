# 数据迁移与备份

Utility 可以把配置、数据库、记忆库、笔记与终端工作区整合成一个 ZIP 数据包，用于备份或迁移到另一台 Mac。

## 导出用户数据

方式一：设置（`⌘,`）→ 数据与迁移 → 导出用户数据…，选择范围后保存 ZIP。

方式二：命令行：

```bash
utility archive-check --scopes
utility archive-check --export ~/Desktop/utility-backup.zip
utility archive-check --export backup.zip --scope config,memory,local,terminal,notes
utility archive-check --export backup.zip --secrets
```

可选范围：

| 范围 | 内容 | 默认勾选 |
| --- | --- | --- |
| `config` | `config.yaml`、`agent-gateway.yaml`、`projects.json`、`prompts/`、`retrieval_thresholds.json` | 是 |
| `memory` | 记忆库与 Qdrant 快照（热层、归档层、冷层） | 是 |
| `local` | 剪贴板、Stage 暂存等本地数据 | 是 |
| `terminal` | 终端工作区与会话元数据 | 是 |
| `notes` | 笔记目录与 RSS 产出目录 | 是 |
| `usage` | 用量与工具输出数据库（体积较大） | 否 |

- 默认不包含 API 密钥；勾选「包含 API 密钥」后以明文保留 `apiKey`，请妥善保管
- 勾选 `memory` 时，导出前会通过 gateway 生成并校验 Qdrant 记忆快照（schema `agent-gateway/memory-snapshot/v1`）；快照不完整时直接失败，不会生成缺数据的包
- 导出包包含 `manifest.json`（格式版本、应用版本、范围、逐文件 SHA-256、外部目录记录等）

## 导入与换机

新机器首次启动进入「导入配置」步骤时选择 ZIP；也可以在设置的数据与迁移页面或命令行导入：

```bash
utility archive-check --import backup.zip --dry-run
utility archive-check --import backup.zip
utility archive-check --import backup.zip --policy overwrite --remap notes=/path/to/notes --qdrant-destination /path/to/qdrant
```

导入流程：

1. 解压到临时目录并校验 `manifest.json` 与全部文件哈希
2. 校验记忆快照：完整性、嵌入模型一致性、集合点数与分片；不一致会拒绝导入并给出本地化错误
3. 比对数据库表名集合，不一致时拒绝并列出差异
4. 备份当前配置到 `~/.config/utility.backup-<时间戳>/`
5. 替换核心文件、复制外部目录（笔记与 RSS 产出），按策略处理同名文件（`skip` 默认或 `overwrite`）
6. 恢复 Qdrant 记忆快照；gateway 尚未安装时延迟到安装完成后重试

外部目录默认恢复到归档记录的路径，也可以在导入时改选；只有 `mcp.knowledgeBasePath` 与 `rss.daily.outputDir` 会被改写。Qdrant 数据目录在导入时可另选目标，并同时更新 `config.yaml` 与 `agent-gateway.yaml` 中的路径。

如果导入失败，向导会自动回滚到导入前的状态，并提示备份目录位置。

## 首次启动向导

新机器首次启动时按以下顺序完成环境准备：

1. **导入配置**：选择 ZIP 或跳过
2. **检查依赖**：Xcode 命令行工具（可选）、Homebrew、Python 3.12+、tmux、gateway wheel 与 Python 依赖、嵌入模型、重排模型
3. **安装依赖**：确认后安装缺失项；Homebrew 通过终端执行官方脚本，其余由应用执行；每步输出 `[Setup]` 日志
4. **完成**

## 回滚

导入备份位于 `~/.config/utility.backup-<yyyyMMddHHmmss>`：

```bash
ditto ~/.config/utility.backup-<时间戳>/ ~/.config/utility/
```

外部目录可从备份的 `external-<role>/` 覆盖回目标目录。导入失败的临时目录会自动清理。

## 限制

| 项 | 上限 | 超限行为 |
| --- | --- | --- |
| 导出包大小 | 8 GB | 中止，不留下半成品 ZIP |
| 文件数量 | 100,000 | 中止并提示缩小范围 |
| 整体导出时间 | 600 秒 | 中止并保留日志 |
| 单个 SQLite 备份 | 120 秒 | 中止整个导出 |
| 解压与校验时间 | 300 秒 | 中止导入并保留临时目录 |
| 模型下载 | 1800 秒 | 终止进程并标记失败，不阻塞启动 |

## 相关命令

```bash
utility archive-check --roundtrip     # 临时目录内完成导出与导入往返校验
utility setup-check                   # 检查依赖状态
```

完整归档格式与安全约束见仓库架构文档 `.claude/docs/architecture/portability.md`。
