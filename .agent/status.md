# 项目状态

## 当前目标

2026-12-21 依赖升级与版本 `1.3.15` 部署完成（15:27 打包、15:30 启动核验通过）：SwiftPM 升级 GRDB 7.12.1、Yams 6.4.1、SwiftTerm 1.99.6、swift-png 4.5.3；宿主生产 venv 同步 gateway 已测版本并移除孤儿 jusText；包内 constraints 已为新快照，约束安装一次成功无回退；两仓文档契约已同步。

- 2026-12-18 双仓清理保留记录：已移除 `MarkdownPreviewView` 及 `marked` 资源、`menubar-icon*` 资源、`PanelManager.hasVisiblePanel`、`PythonScriptRunner.runCaptureOutput` 与 `PythonProcessError`、`RSSDigestRender.summaryLine`、`GatewayEntry.astExtractor`、失效迁移脚本 `scripts/memory-status-migrate.py`；文档：`scanner.md` 移除，`design-notes.md` 归档到 `.agent/plans/legacy/`，架构文档与索引同步，README 双语重写；保留 `EventBus.unsubscribe(_:id:)` / `unsubscribeAll(for:)`、`TodaySummary.cache_read_tokens`、`core/synonyms.py`；已移除 gateway 旧 `config.yaml` / `UTILITY_*` 兼容层与 `.utility/` 项目状态回退。

## 进行中

- 2026-12-19 架构整改已完成并验证：Core 去 UI（UI 移入 App/UI，平台适配与协议移入 Platform，`check-architecture.py` 守卫）、`workspaces.json` flock 串行与 protocol 合并（损坏先隔离）、`EventBus` 类型化 `EventKey<Payload>`、gateway `contracts/data.json` 双向校验、隔离 E2E 回归。
- 待用户 L3：设置窗口真实交互与保存生效（12-16 全配置可视化设置，136/136 键覆盖）；终端/SwiftTerm 升级后交互回归。
- 12-02 审查遗留观察项：recall p95 4,144.73 ms（已加埋点，待归因）；冷层 1,023 条空正文（暂不动）；RSS 285 条无 `created_at`。
- 待办：Dock 退出误报（exit 0 后仍显示「在后台运行」）；换机迁移剩余「真实依赖安装与 Homebrew 拉起」L3。
- 2026-12-11 下线知识卡片、12-15 质量评分、12-16 设置项改造、12-20 提示词模板设置均已完成代码与 L2 验证；12-17 起记忆事实 v6 与锚点迭代已随 gateway 上线。

## 阻塞

- 无

## 最近验证

| 时间 | 命令 | 结果 |
| --- | --- | --- |
| 2026-12-21 | 基座升级 1.7.2 → 1.7.3 后 `verify-instantiation.sh` | 0 errors / 0 warnings；`check-overfitting.py` 459 files, 0 findings |
| 2026-12-21 | 部署核验 1.3.15 | 包内 constraints 新快照、约束安装一次成功、9001/8613 健康、15:30 起日志无 ERROR |
| 2026-12-21 | `bash scripts/run-tests.sh` | 通过（203 tests，9/9 过拟合门） |
| 2026-12-21 | `python3 scripts/check-overfitting.py` | 457 files, 0 findings |
| 2026-12-21 | SwiftPM 两批升级后 `swift build` 与 `bash scripts/run-tests.sh` | 通过（203 tests，9/9 检查） |
| 2026-12-21 | 生产 venv `pip check`、导入与隔离 `--check` | 通过（保留 protobuf 6.33.6/tokenizers 0.23.3） |
| 2026-12-19 | `swift build` | Build complete |
| 2026-12-19 | `bash scripts/run-tests.sh` | 通过（172 tests，含架构、数据契约、l10n、workspace、archive、setup 检查） |
| 2026-12-19 | `bash scripts/e2e-isolated.sh` | 通过（初始同步、增量、lookup/impact、registry 清空） |
| 2026-12-19 | `bash scripts/e2e-settings.sh` | 通过（138/138、roundtrip ok、14 渲染目录） |

## 基座

- `seed_version: 1.7.3`（2026-12-21 15:49 升级 1.7.2 → 1.7.3：新增 `.agent/rules/protocolization.md` PRO-01 至 PRO-06，`build`/`review` 技能规则读取与 `.claude/CLAUDE.md` 规则索引接入；跳过 `protocols/zh/protocol.md`（种子协议层，不复制进项目）；无冲突（项目无同名规则，技能仅增量更新并保留既有定制）；回退依据：升级前提交 `0738318`，回退删除 `.agent/rules/protocolization.md`、恢复 build/review 技能与 CLAUDE.md 并写回 `seed_version: 1.7.2`；`verify-instantiation.sh` 0 errors / 0 warnings）。
