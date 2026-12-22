# 项目状态

## 当前目标

2026-12-22 两仓类型安全改造完成，Utility 1.3.19 已部署并核验核心功能：gateway 全仓 mypy strict 380 source files、1487 tests、ruff/契约/配置 schema/过拟合门禁通过；utility 253 tests、动态访问门禁 2 hits 白名单通过、e2e-settings 与 VM 隔离端到端通过；生产 1.3.19 签名、契约/wheel/venv/prompts 一致，9001/8613 健康，真实 recall/project_lookup 与隔离 CLI 往返通过。

2026-12-21 跨仓协议化 P0-P9 收口并同步两仓文档契约：gateway 导出 16 个契约 + manifest，本仓 `Sources/Gateway/*.json` 逐字节一致，`check-contracts.py` 16 项与 7 个生成器校验通过；`1.3.17` 已部署，生产 `anchor_worthy` 自动重判首轮 57 → 5 条 NULL 待退避重试，旧告警文案源码已改为提示自动重判（待下次打包生效）；生产配置 7 个失效键已清理、Qdrant 37 个陈旧锁移入废纸篓；依赖升级与 `1.3.15` 部署核验曾完成（SwiftPM GRDB 7.12.1、Yams 6.4.1、SwiftTerm 1.99.6、swift-png 4.5.3；宿主生产 venv 同步 gateway 已测版本并移除孤儿 jusText）。

- 2026-12-18 双仓清理保留记录：已移除 `MarkdownPreviewView` 及 `marked` 资源、`menubar-icon*` 资源、`PanelManager.hasVisiblePanel`、`PythonScriptRunner.runCaptureOutput` 与 `PythonProcessError`、`RSSDigestRender.summaryLine`、`GatewayEntry.astExtractor`、失效迁移脚本 `scripts/memory-status-migrate.py`；文档：`scanner.md` 移除，`design-notes.md` 归档到 `.agent/plans/legacy/`，架构文档与索引同步，README 双语重写；保留 `EventBus.unsubscribe(_:id:)` / `unsubscribeAll(for:)`、`TodaySummary.cache_read_tokens`、`core/synonyms.py`；已移除 gateway 旧 `config.yaml` / `UTILITY_*` 兼容层与 `.utility/` 项目状态回退。

## 进行中

- 2026-12-22 两仓类型安全改造已完成代码、两轮独立 review、复核修复、VM 隔离端到端验证并随 Utility 1.3.19 部署核验，用户已明确授权本轮提交推送；残余限制见 `.agent/plans/2026-12-21-two-repo-type-safety/tasks.md`。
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
| 2026-12-22 | 基座升级 1.8.0 → 1.9.0 后 `verify-instantiation.sh` | 0 errors / 0 warnings |
| 2026-12-22 | 1.3.19 部署核验（L3） | 应用签名有效；包内 17 契约/wheel 191 py/venv 191 py/50 提示词与源一致；9001/8613 健康；真实 recall 与 project_lookup 成功；隔离 HOME settings/archive/workspace 往返通过；启动后日志无 ERROR/Traceback |
| 2026-12-22 | `bash scripts/run-tests.sh` / `bash scripts/e2e-settings.sh` | 通过（253 tests，9/9 检查，dynamic access 2 hits 均在白名单，overfitting 536 files 0 findings；coverage 127/127、roundtrip ok、14 分类渲染、生产配置哈希未变） |
| 2026-12-22 | gateway 全量验证 | 1487 tests OK（skipped=1）、mypy strict 380 source files Success、ruff format 429 files / check、契约/配置 schema/overfitting 513 files/pip check/git diff --check 通过、cast(Any)/type: ignore 扫描 0 |
| 2026-12-22 | VM `utility-env` 隔离端到端（L3，复核后重跑） | `UTILITY_VM_E2E_OK`（settings/archive/workspace/setup/render 14 分类）；`GATEWAY_VM_E2E_OK`（契约、schema、隔离 check、349 定向测试、边界探针）；VM 全量 discover 10 分钟未结束已终止；VM 已停，临时文件入废纸篓 |
| 2026-12-21 | `python3 scripts/check-contracts.py` / `python3 scripts/gen-contracts.py --check` | ok（16 项契约、7 个生成器；两仓 16 契约 + manifest 逐字节一致） |
| 2026-12-21 | `bash scripts/run-tests.sh` | 通过（228 tests，8/8 检查，overfitting 530 files 0 findings） |
| 2026-12-21 | `bash scripts/e2e-settings.sh` | 通过（coverage 127/127、roundtrip ok、72 生成键覆盖、14 分类渲染、生产配置哈希未变） |
| 2026-12-21 | `python3 scripts/check-overfitting.py` | 530 files, 0 findings |
| 2026-12-21 | 基座升级 1.7.3 → 1.8.0 后 `verify-instantiation.sh` | 0 errors / 0 warnings；`check-overfitting.py` 475 files, 0 findings |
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

- `seed_version: 1.8.0`（2026-12-21 16:14 升级 1.7.3 → 1.8.0：`agent.platform: claude-code` 迁移为 `agent.platforms: [claude-code]`；9 个路径规则权威正文迁入 `.agent/rules/`、`.claude/rules/` 改为 `paths` 头部加指针；7 个技能权威正文迁入 `.agent/skills/<name>/SKILL.md`、`.claude/skills/` 改为 `name`/`description` 加指针；`collaboration.md` 增补 COL-09；跳过 `protocols/zh/protocol.md`（种子协议层，不复制进项目）；无冲突；回退依据：升级前提交 `a91311f`，回退恢复 `.claude` 原文件并移除新增 `.agent` 权威副本、写回 `seed_version: 1.7.3` 与 `agent.platform: claude-code`；`verify-instantiation.sh` 0 errors / 0 warnings）。
- `seed_version: 1.9.0`（2026-12-22 14:33 UTC+8 升级 1.8.0 → 1.9.0：`.agent/rules/engineering.md` 将 ENG-03 更新为强类型检查并新增 ENG-08 程序化检测（种子正文逐字一致）；`.agent/profile.yaml` 更新 `seed_version: 1.9.0`；`.agent/status.md` 记录升级；跳过项：`protocols`/`adapters` 属种子层不复制；冲突：无；回退依据：本次 diff（上述三文件）；`verify-instantiation.sh` 0 errors / 0 warnings）。
