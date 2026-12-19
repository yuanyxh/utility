# 项目状态

## 当前目标

2026-12-18 进行双仓清理：死代码/死架构去除、文档整理、README 重写。当前版本 `1.2.93`。

- 已移除：`MarkdownPreviewView` 及 `marked` 资源、`menubar-icon*` 资源、`PanelManager.hasVisiblePanel`、`PythonScriptRunner.runCaptureOutput` 与 `PythonProcessError`、`RSSDigestRender.summaryLine`、`GatewayEntry.astExtractor`、失效迁移脚本 `scripts/memory-status-migrate.py`
- 文档：`scanner.md` 移除，`design-notes.md` 归档到 `.agent/plans/legacy/`，架构文档与索引同步；README 双语重写
- 保留：`EventBus.unsubscribe(_:id:)` / `unsubscribeAll(for:)`、`TodaySummary.cache_read_tokens`、`core/synonyms.py`（预留/兼容项）
- 已移除：gateway 旧 `config.yaml` / `UTILITY_*` 兼容层与 `.utility/` 项目状态回退；utility `ScannerConfig` 不再读取 `.utility/config.json`
- 验证：`swift build`、`scripts/run-tests.sh`、`gen-l10n.py --check`、`check-l10n-contract.py`、`check-gateway-entries.py`

## 进行中

- 2026-12-19 架构整改已完成并验证：Core 去 UI（UI 移入 App/UI，平台适配与协议移入 Platform，`check-architecture.py` 守卫）、`workspaces.json` flock 串行与 protocol 合并（损坏先隔离）、`EventBus` 类型化 `EventKey<Payload>`、gateway `contracts/data.json` 双向校验、隔离 E2E 回归。
- 待用户 L3：设置窗口真实交互与保存生效（12-16 全配置可视化设置，136/136 键覆盖）。
- 12-02 审查遗留观察项：recall p95 4,144.73 ms（已加埋点，待归因）；冷层 1,023 条空正文（暂不动）；RSS 285 条无 `created_at`。
- 待办：Dock 退出误报（exit 0 后仍显示「在后台运行」）；换机迁移剩余「真实依赖安装与 Homebrew 拉起」L3。
- 2026-12-11 下线知识卡片、12-15 质量评分、12-16 设置项改造均已完成代码与 L2 验证；12-17 起记忆事实 v6 与锚点迭代已随 gateway 上线。

## 阻塞

- 无

## 最近验证

| 时间 | 命令 | 结果 |
| --- | --- | --- |
| 2026-12-19 | `swift build` | Build complete |
| 2026-12-19 | `bash scripts/run-tests.sh` | 通过（172 tests，含架构、数据契约、l10n、workspace、archive、setup 检查） |
| 2026-12-19 | `bash scripts/e2e-isolated.sh` | 通过（初始同步、增量、lookup/impact、registry 清空） |
| 2026-12-19 | `bash scripts/e2e-settings.sh` | 通过（138/138、roundtrip ok、14 渲染目录） |
| 2026-12-18 | `swift build` | Build complete |
| 2026-12-18 | `bash scripts/run-tests.sh` | 通过（165 tests，含 l10n、契约、workspace、archive、setup 检查） |
| 2026-12-16 | `bash scripts/e2e-settings.sh` | 136/136、roundtrip ok、14 渲染 PNG |
| 2026-12-16 | `run-tests.sh`（158 tests） | 通过 |

## 基座

- `seed_version: 1.7.1`（2026-12-16 升级，`verify-instantiation.sh` 0 errors / 0 warnings）。
