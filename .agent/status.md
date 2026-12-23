# 项目状态

## 当前目标

2026-12-23 架构收敛阶段 3 性能与一致性清理（agent-gateway，未提交；阶段 4-5 待逐阶段计划审核）：`anchor_facts.py` 新增批量事实加载与单条 CTE 批量锚点解析（保留 entity_id/name/alias 语义与空 token 键），`anchor_summary_store.py` 新增批量 `summary_views`、单连接 `db_summary_stats` 与统一 `_coerce_sections`，`anchor_relations.py` 抽出 `iter_neighbor_edges` 共享邻居 SQL，`anchors.list_anchors` 改批量读取并只对有主语证据事实的缺失/stale 锚点入队，`anchor_summary_refresh.schedule_access` 复用 active 查询。验证：gateway 全量 1624 tests OK（skipped=1）、ruff/format/mypy 414 files/overfitting 547 files 0；查询预算 trace：`anchor_list` 4/6 次、`db_summary_stats` 3 次、`summary_views` 3 次（注入 1 次）、`summary_facts_batch` 2 次；独立 review 首轮 2 应修 + 1 建议已修复，复审可合并 0 findings；隔离 L3（真实服务+mock LLM+合成 v10 200 锚点/500 事实库）health、`anchor_list` 29.8ms、`anchor_get` 7.7ms、状态接口 11.0ms 及 db stats 一致、仅 object 锚点不入队、主语缺失锚点刷新成功、日志无 ERROR/Traceback 与隐私标记、SIGTERM 139.5ms（rc=-15）、临时环境已清理；阶段 3 计划/任务/总纲检查点 C 与架构文档已勾选更新。2026-12-23 22:51 已部署 Utility 1.3.30 并只读核验：app wheel 与生产 mcp-venv 各 207 个 `.py` 与源仓逐文件 sha256 一致，进程 utility 61925 / Token Proxy 61963 / MCP 61964 于 22:51 启动，9001 与 8613 `/health` 正常，`GET /api/memory/anchor-summaries` 返回队列与 DB 统计正常，server.log/debug.log 尾部无 ERROR/Traceback。
2026-12-23 架构收敛阶段 2 状态显式化（已随 Utility 1.3.29 部署核验并提交，阶段 3-5 待逐阶段计划审核）：`AnchorSummaryRefreshRuntime` 取代刷新模块全局状态，按 `(db_path, anchor_id, lang)` 去重、daemon 线程执行、contextvar 绑定（ASGI/后台任务/写入钩子 no-op）、`stop()` ≤1s 忽略迟到结果；`due_for_access` 过滤退避与 LLM 未配置并统计 `queue.skipped`，API 契约双仓同步；review 发现的归档 `run_in_executor` contextvar 丢失已改 `asyncio.to_thread` 并补回归测试；gateway 1615 tests OK（skipped=1）、ruff/format/mypy 413 files/overfitting 546 files 0 通过；utility run-tests 266 tests 0 failures 9/9、check-contracts 16 项、overfitting 556 files 0；隔离 L3 真实服务+mock LLM：health、状态接口 skipped、退避跳过、访问与显式刷新、SIGTERM 0.149s 退出、server.log 无 ERROR/Traceback。

2026-12-23 架构收敛阶段 1 模块收敛（已随 Utility 1.3.28 部署核验并提交，阶段 2-5 待逐阶段计划审核）：按 `.agent/plans/2026-12-23-architecture-convergence/stages/01-module-convergence/` 拆分 `anchors.py`、`anchor_summary.py`、`server_memory.py`、`server.py`，无兼容 shim；独立 review 4 项已修复；gateway 1598 tests OK（skipped=1）、ruff/format/mypy/overfitting 通过；隔离 L3 真实进程 + mock LLM 验证工具/锚点/召回字段与摘要刷新通过（日志无 ERROR/Traceback；uvicorn 0.58 信号重抛退出码 -15 已记录）；utility 同步模块文档与计划/状态，未改业务代码；已部署 1.3.28 并提交。

2026-12-23 锚点关联画像与摘要同步（与 agent-gateway 同步，未提交）：同步 `Sources/Gateway/{api,data,memory,prompts,tools}.json` 与 `anchor_summary.md` 双语副本；`PromptCatalog` 增加 `memory_anchor` 分组与 `anchor_summary` 本地化名称（中英），生成 L10nKeys/契约；`contract_checks.py` 注册 `memory_anchor` runtime；文档同步 25 提示词/6 分组、schema v10、摘要缓存与关联画像说明。验证：`gen-l10n.py --check` 728 keys、`check-contracts.py` 16 项、`check-prompts-contract.py` 25/6、`check-overfitting.py` 0 findings、`bash scripts/run-tests.sh` 266 tests 0 failures 9/9、`bash scripts/e2e-settings.sh` 通过（coverage 125/125、生产配置哈希未变）；未提交。

2026-12-23 记忆锚点相关性本地化（与 agent-gateway 同步，未提交）：移除旧 LLM 相关性链路对应的 `anchor_relevance` 提示词副本（`Sources/Gateway/prompts/{zh-Hans,en}/anchor_relevance.md` 移入废纸篓）、`PromptCatalog` 条目与 `settings.prompt_name_anchor_relevance` i18n，提示词 25→24；同步 gateway 重导出的 `Sources/Gateway/{config,data,env,memory,prompts}.json` 并运行 `gen-l10n.py`/`gen-config-schema.py`/`gen-memory-contract.py`/`gen-domain-contracts.py` 更新生成文件；README 双语、`.claude/CLAUDE.md`、`.claude/docs/architecture/memory-brain.md` 与 `llm-and-prompts.md` 同步 schema v9 `fact_embeddings`、本地混合相关性（字面/向量/画像先验 + CrossEncoder reranker + 正分阈值 + 降级 + 核心槽位直带）、可观测 `anchors_relevance`/日志、`backfill_fact_embeddings.py` 与 12 个 anchors 配置键。验证：`swift build`、`bash scripts/run-tests.sh`（263 tests 0 failures、9/9 checks、overfitting 538 files 0 findings）、`bash scripts/e2e-settings.sh`（coverage 125/125、roundtrip ok、生产配置哈希未变）、`check-contracts.py` 16 项、`gen-contracts.py --check` 7 生成器、`gen-l10n.py --check` 726 keys、`check-prompts-contract.py` 24 prompts/5 groups；VM `utility-env` L3 隔离实测 gateway 本地相关性端到端（复制生产 v8 库，dry-run 404 只读、v9 迁移+备份、懒回填 40、二次复用、apply 补 364 共 404、质量 9 样本 topK 9/9 vs 9/9、reranker 降级、mock LLM 0 请求、日志无隐私泄漏；详见 `.agent/sandbox.md`）。未提交、未部署；未对生产配置/数据库执行迁移或回填（测试仅使用只读副本，任务收尾按规则写入记忆条目除外）。2026-12-23 10:54 已随 Utility 1.3.25 部署核验：9001/8613 健康、新进程 10:54:02；生产 venv 193 个 `.py`、17 份契约、48 个提示词（24×2）与源一致且无 `anchor_relevance`；生产库自动迁移 v9（`pre-v9` 备份、`integrity_check=ok`），首次 recall 懒回填 40 条（404 中 364 待懒回填/预热、哈希全匹配）；生产 recall `anchors_relevance` 正常（reranker、embedded 二次 0、anchor ~100-165ms、总 ~1.73-1.93s）；部署后日志 0 ERROR/Traceback、0 旧 judge/LLM 调用；`PromptCatalog loaded 24 entries`。

2026-12-23 冷层空正文闭环：`memory_graph.sqlite` 冷层节点 `metadata.fact` 缺失 1,021 条（12-02 记录 1,023 条）根因为 `link.record_cold_memory` 在 2026-11-09 `a86ce6c` 之前未写入 `fact`；新增 `agent-gateway/scripts/backfill_cold_fact.py`（只读复制冷层 Qdrant、从 `payload.content` 回填、默认 dry-run、`--apply` 前备份），生产回填 `updated=1021`（备份 `memory_graph.sqlite.bak-20261223091357`），冷层 1,838/1,838 全部有 `fact`，复跑 dry-run `to_update=0`、`pragma integrity_check=ok`、9001 `/health` ok；`tests/test_cold_fact_backfill.py` 2 tests OK、ruff/mypy 通过；脚本与测试未提交。

2026-12-22 LLM 调用稳定性改造 + 移除 `general.httpTimeout`/`general.httpRetryCount`（与 agent-gateway 同步，未提交；用户要求 review 与端到端虚拟机隔离验证）：Swift `OpenAIClient` 接入 `LLMCallPolicy`（`LLMFailureKind` 细分、`LLMRetryPolicy` 总尝试 ≤2 仅后台、结构化 `[llm]` JSON 日志），`MCPClient.chat` 支持 `background` 并按重试预算计算传输超时、透传失败 `kind`；RSS 预览翻译标记 `background: true`（`chatJSON` 自带重试环保持单次 transport attempt）；移除宿主 `SERVER_TIMEOUT` 注入与 `general.httpTimeout`/`general.httpRetryCount` 整套配置同步（default-config、ConfigTypes、SettingsCatalog、表单、i18n、测试、文档；`GatewayConfigSchema.swift` 与 4 份契约同步）。独立 review 发现 6 项并修复：summarize 重试叠加（外层 JSON 重试保持单次 transport attempt，无外层调用点下沉 `BACKGROUND_RETRY`）、宿主 URLSession 后台超时覆盖 gateway 2 次尝试、`/api/llm/chat` 用 `chat_result` 保留 truncation/empty 旧成功语义并返回失败 `kind`、文档修正 `relevance.*` 无 env 映射与 Swift/Python 分类范围、清理旧配置注释/计划。验证：`swift build -c release`、`bash scripts/run-tests.sh` 通过（262 tests 0 failures，9/9 检查，契约 16 项、overfitting 538 files 0 findings、dynamic access 2 hits 白名单）、`bash scripts/e2e-settings.sh` 通过（coverage 125/125、roundtrip ok、14 分类渲染、生产配置哈希未变）；VM `utility-env` L3 隔离实跑通过（release 二进制 SHA `f6e7eee6…`，`UTILITY_VM_E2E_OK`）；已随 Utility 1.3.20 部署核验（9001/8613 健康、生产 venv 22/22 修改模块与源一致、bundle 契约与默认配置一致、日志无错误）；生产 config 旧键已移除（SHA `17c2a9e8…`）；用户已授权提交推送。

2026-12-22 两仓类型安全改造完成，Utility 1.3.19 已部署并核验核心功能：gateway 全仓 mypy strict 380 source files、1487 tests、ruff/契约/配置 schema/过拟合门禁通过；utility 253 tests、动态访问门禁 2 hits 白名单通过、e2e-settings 与 VM 隔离端到端通过；生产 1.3.19 签名、契约/wheel/venv/prompts 一致，9001/8613 健康，真实 recall/project_lookup 与隔离 CLI 往返通过。

2026-12-21 跨仓协议化 P0-P9 收口并同步两仓文档契约：gateway 导出 16 个契约 + manifest，本仓 `Sources/Gateway/*.json` 逐字节一致，`check-contracts.py` 16 项与 7 个生成器校验通过；`1.3.17` 已部署，生产 `anchor_worthy` 自动重判首轮 57 → 5 条 NULL 待退避重试，旧告警文案源码已改为提示自动重判（待下次打包生效）；生产配置 7 个失效键已清理、Qdrant 37 个陈旧锁移入废纸篓；依赖升级与 `1.3.15` 部署核验曾完成（SwiftPM GRDB 7.12.1、Yams 6.4.1、SwiftTerm 1.99.6、swift-png 4.5.3；宿主生产 venv 同步 gateway 已测版本并移除孤儿 jusText）。

- 2026-12-18 双仓清理保留记录：已移除 `MarkdownPreviewView` 及 `marked` 资源、`menubar-icon*` 资源、`PanelManager.hasVisiblePanel`、`PythonScriptRunner.runCaptureOutput` 与 `PythonProcessError`、`RSSDigestRender.summaryLine`、`GatewayEntry.astExtractor`、失效迁移脚本 `scripts/memory-status-migrate.py`；文档：`scanner.md` 移除，`design-notes.md` 归档到 `.agent/plans/legacy/`，架构文档与索引同步，README 双语重写；保留 `EventBus.unsubscribe(_:id:)` / `unsubscribeAll(for:)`、`TodaySummary.cache_read_tokens`、`core/synonyms.py`；已移除 gateway 旧 `config.yaml` / `UTILITY_*` 兼容层与 `.utility/` 项目状态回退。

## 进行中

- 2026-12-23 两仓重复代码收敛 T1-T10 完成并随 Utility 1.3.26 部署核验：生产 venv 25 个修改/新增 gateway 模块与源码一致，48 个提示词、16 份 bundle 契约一致，wheel 含 `config_defaults.py`/`parsers/common.py`/`memory/backup.py`；9001 `/health` ok、8613 HTTP 200，启动后 `server.log`/`debug.log` 无 ERROR/Traceback；用户已授权提交并推送。
- 2026-12-23 记忆锚点相关性本地化已随 Utility 1.3.25 部署并核验；两仓改动仍未提交，待你确认是否提交/推送及是否用 `backfill_fact_embeddings.py --apply` 预热剩余 364 条 fact 嵌入（当前生产已懒回填 self 40 条，其余锚点首次 recall 时按需回填）。
- 2026-12-23 冷层空正文已闭环：存量 1,021 条回填完成且自 2026-11-09 起不再产生；待你确认是否提交 `agent-gateway` 新增回填脚本与测试。
- 2026-12-22 两仓类型安全改造已完成代码、两轮独立 review、复核修复、VM 隔离端到端验证并随 Utility 1.3.19 部署核验，用户已明确授权本轮提交推送；残余限制见 `.agent/plans/2026-12-21-two-repo-type-safety/tasks.md`。
- 2026-12-19 架构整改已完成并验证：Core 去 UI（UI 移入 App/UI，平台适配与协议移入 Platform，`check-architecture.py` 守卫）、`workspaces.json` flock 串行与 protocol 合并（损坏先隔离）、`EventBus` 类型化 `EventKey<Payload>`、gateway `contracts/data.json` 双向校验、隔离 E2E 回归。
- 待用户 L3：设置窗口真实交互与保存生效（当前覆盖 125/125 键）；终端/SwiftTerm 升级后交互回归。
- 12-02 审查遗留观察项：recall 延迟优化已随 Utility 1.3.24 部署验证（warm trace p50 3,760→2,540 ms、hidden p50 4,279→8 ms，首次冷启动 5,732 ms，expand 686 ms 未改善，p95 待更多样本）；冷层空正文已闭环（2026-12-23 回填 1,021 条，见 `backfill_cold_fact.py`）；RSS 285 条无 `created_at`。
- 待办：Dock 退出误报（exit 0 后仍显示「在后台运行」）；换机迁移剩余「真实依赖安装与 Homebrew 拉起」L3。
- 2026-12-11 下线知识卡片、12-15 质量评分、12-16 设置项改造、12-20 提示词模板设置均已完成代码与 L2 验证；12-17 起记忆事实 v6 与锚点迭代已随 gateway 上线。

## 阻塞

- 无

## 最近验证

| 时间 | 命令 | 结果 |
| --- | --- | --- |
| 2026-12-23 | Utility 1.3.26 部署核验 | 二进制 15:13:38；utility 27303（15:14:15）、MCP 27341 / proxy 27340（15:14:18）；9001 `/health` ok、8613 HTTP 200；生产 venv 25 个修改/新增 gateway 模块与源码一致、48 提示词一致、16 份 bundle 契约一致；wheel 含新模块；`server.log`/`debug.log` 无 ERROR/Traceback（L2） |
| 2026-12-23 | `swift build` / `bash scripts/run-tests.sh` / `bash scripts/e2e-settings.sh` / 契约与 i18n 检查（相关性本地化） | 通过：263 tests 0 failures、9/9 checks、overfitting 538 files 0 findings、dynamic access 2 hits 白名单；coverage 125/125、roundtrip ok、生产配置哈希未变；contracts 16 项、7 生成器、l10n 726 keys、prompts 24/5 groups（L1/L2） |
| 2026-12-23 | VM `utility-env` 隔离 L3 实测（gateway 本地相关性，复制生产 v8 库 + Qdrant + 模型） | 通过：dry-run 只读 404/404；v9 迁移+`pre-v9` 备份；懒回填 40 → 复用 0（选择稳定）；apply 补 364 共 404、哈希全匹配、幂等+备份；质量 9 样本 topK 9/9 vs 9/9、top1 4/9 vs 2/9、reranker 9/9；anchor p50 607ms/p95 698ms、总 p50 2.62s/p95 3.42s；降级 `lexical_vector` kept 8；mock LLM 0 请求、日志 0 ERROR/Traceback 且无隐私泄漏；VM/宿主临时文件入废纸篓、VM 已停、端口无残留 |
| 2026-12-23 | `scripts/backfill_cold_fact.py` dry-run / `--apply`（gateway） | 存量 1,021 条冷层节点回填 `metadata.fact`，冷层 1,838/1,838 全部有 `fact`，备份 `memory_graph.sqlite.bak-20261223091357`；复跑幂等 `to_update=0`、`integrity_check=ok`、9001 `/health` ok；`tests/test_cold_fact_backfill.py` 2 tests OK、ruff/mypy 通过（L2） |
| 2026-12-22 | `swift build` / `swift test` / `bash scripts/run-tests.sh` / `bash scripts/e2e-settings.sh`（LLM 稳定性 + 配置项移除 + review 修复） | 通过：LLMCallPolicyTests 10/10，全量 262 tests 0 failures；9/9 检查、契约 16 项、7 生成器、overfitting 538 files 0 findings、dynamic access 2 hits 白名单；coverage 125/125、roundtrip ok、14 分类渲染、生产配置哈希未变 |
| 2026-12-22 | VM `utility-env` 隔离端到端（L3，LLM 稳定性与配置项移除） | `UTILITY_VM_E2E_OK`：release 二进制 SHA-256 `f6e7eee6…` 与宿主一致；`settings-check --coverage --roundtrip` 125/125、roundtrip ok、render 14 PNG、archive/workspace 往返通过；产物默认配置与隔离配置无 `httpTimeout`/`httpRetryCount`；VM 已停、临时文件入废纸篓 |
| 2026-12-22 | Utility 1.3.20 部署核验 | 新进程 utility 77782（17:01:46）、MCP 77848 / Token Proxy 77849（17:01:49）；9001 `/health` ok、8613 `/health` HTTP 200；生产 venv 22 个修改 gateway `.py` 与源一致，bundle 4 份变更契约与源一致，default-config 与二进制无旧配置键；`server.log`/`debug.log` 无 ERROR/Traceback |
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
