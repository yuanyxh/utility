# 两仓重复代码收敛实施计划

**目标：** 消除两仓中会产生行为漂移或高维护成本的重复实现，保持外部行为、契约 JSON 与持久化格式完全不变。
**背景：** 2026-12-23 全仓扫描发现 25 组重复，其中多数是脚本样板、UI 样板或有意双实现；真正需要现在处理的是会导致默认值/契约/数据行为漂移的核心重复。
**架构：** gateway 侧先收束 `core` 默认值、图解析器 helper、备份 helper、快照与实体元数据 helper、MCP 签名与契约字段；utility 侧只收束配置合并与文件/占位符工具。所有共享只能落在架构允许的方向：`core` 不 import `services`。
**技术栈：** Python 3.12 / mypy strict / ruff；Swift / AppKit / SPM / GRDB / Yams。
**计划状态：** 已执行（T1-T10 全部完成）
**依据：** `.agent/plans/archive/2026-12-23-duplicate-code-audit/report.md`；`agent-gateway/CLAUDE.md` 架构边界；`.claude/docs/architecture/{config,contracts,project-graph,memory-brain,mcp-server,portability}.md`。

## 非目标

- 不合并两仓 `check-overfitting`：两仓需独立运行，无共享 Python 包；现有差异是仓库规则配置差异而非算法核心，先保留并在后续独立决策是否抽 profile + 同步校验。
- 不合并 Swift/Python 镜像实现：`LLMCallPolicy`、`composeUserPrompt`、`MemorySnapshotValidator` 属跨语言双端校验，单源化需改变离线预检/运行时依赖边界，本次保留。
- 不重构热冷两层镜像路径（`recall`/`rebuild`/`autocalibrate`/`anchor_validation`）、L1 脚本评测脚手架与 UI/样板函数族；改动面大于收益。
- 不处理测试夹具重复、`examples/` 双语镜像、合法生成文件与 `Sources/Gateway/*.json` 契约副本。
- 不新增配置键、不改数据库 schema、不改契约字段内容、不提交。

## 全局约束

- 行为与输出字节级不变：所有修改先有测试或契约基线，完成后 `--check-contracts`、`--check-config-schema` 与 `gen-contracts.py --check` 均通过。
- gateway 依赖方向 `core/ ← services/* ← services/mcp/`；`tests/test_architecture.py` 必须通过，禁止 `core` import `services`。
- 不新增 `[String: Any]` / `JSONSerialization`；gateway 走 `JsonValue`/`ConfigValue`，utility 走 `ConfigValue`/Codable DTO。
- 删除文件必须移入废纸篓；禁止未经授权提交、推送、部署。
- 运行 gateway 命令使用 `PYTHONPATH=src .venv/bin/python`；运行 utility 命令使用仓库根 `python3` 与 `swift`。

## 复杂度追踪

无。

## 假设

- 假设 A：扫描报告中的行号与函数名对应当前工作区；执行前先核对 `git status` 与目标文件无漂移，若漂移先按当前代码重定位。
- 假设 B：合并前后 schema 默认值与运行时默认值数值、类型、顺序一致；若任何契约 JSON 或 Swift 设置覆盖测试变化，停止并修计划而非改契约。
- 假设 C：备份 helper 统一后保留每个调用方的文件名前缀、时间戳格式、同前缀去重语义与 timeout 差异。

## 取舍

| 决策 | 代价 | 什么证据会让我改主意 |
|---|---|---|
| gateway 共享默认值放 `core` 中性模块 | 多一个 core 文件，服务层改为导入常量 | 出现架构测试要求 core 不得承载业务默认值 |
| 图解析器只抽逐字/近逐字 helper，不重写 `parse` | 保留部分相似骨架 | 后续新增第 7 个语言且 helper 再次复制 |
| 备份 helper 支持 connection 与 path 两种入口 | helper API 比单函数略多 | 测试证明无法同时覆盖 store 迁移与脚本 VACUUM INTO |
| MCP 参数优先用模块级 `Annotated` 类型别名 | 需验证 FastMCP 对别名的 schema 展开 | schema 展开结果与旧 `inputSchema` 不一致且无法用别名保真 |
| Swift 只抽真正重复的工具，不动 UI 与异步重载 | 保留部分小重复 | 后续改动在重复处再次引入行为差异 |

## 交付分档

| 阶段 | 范围 | 交付标准 |
|---|---|---|
| MVP | 任务 1-6 | gateway 默认值、解析器、备份、快照、实体恢复、MCP 签名收敛；两仓现有测试通过、契约字节一致 |
| 完整版 | 任务 1-9 | 增加契约字段、Swift 配置合并与文件工具、LLM 同步/异步重试收敛；全量测试与静态检查通过 |
| 增强 | 任务 10 | 脚本层骨架收敛，不阻塞本次验收 |

## 存储与迁移

本次不改变任何持久化格式；只收束 SQLite 备份 helper 与快照 JSON 写入流程。

| 场景 | 行为 |
|---|---|
| 首次运行（无数据文件） | 不新增文件；`memory.store.connect` 首次建库路径不变，备份 helper 只在已有库且版本低于目标时触发 |
| 有旧格式数据 | schema 自动迁移阈值与 `pre-vN-*.sqlite` 命名不变；统一 helper 仍按前缀查找已有备份并跳过重复迁移前备份 |
| 数据文件解码失败 | 不变：快照 manifest 解码失败仍由 gateway `validate_snapshot` 返回既有错误；SQLite 损坏处理不变 |
| 旧版本程序写回 | 不变：未改 schema 与备份格式，旧版本仍按原有 `.pre-v*` 备份文件恢复 |
| 旧版本读到新数据 | 不产生新数据格式；若回滚代码，仅回滚实现文件，数据库无需迁移或还原 |

## 性能与资源预算

本次为纯重构，不新增资源上限；沿用现有约束：契约单个 JSON 不超过 256KB，utility 归档 `maxBytes=8 GiB`、`maxFiles=100000`、`totalTimeout=600s`，快照 CLI 超时 `600s`。超限行为与现有实现一致，不新增截断或丢弃路径。

## 文件结构

| 文件 | 动作 | 职责 |
|---|---|---|
| `agent-gateway/src/agent_gateway/core/config_defaults.py` | 新建 | 检索、搜索、质量默认值唯一来源 |
| `agent-gateway/src/agent_gateway/services/graph/parsers/common.py` | 新建 | tree-sitter 通用节点、位置、符号辅助函数 |
| `agent-gateway/src/agent_gateway/services/memory/backup.py` | 新建 | SQLite `VACUUM INTO` 备份 helper |
| `agent-gateway/src/agent_gateway/services/memory/snapshot.py` | 修改 | 删除重复客户端初始化块，统一 manifest 写盘 helper |
| `agent-gateway/src/agent_gateway/services/memory/entities.py` | 修改 | 合并 reopen 元数据构造逻辑 |
| `agent-gateway/src/agent_gateway/services/mcp/server_tools.py` | 修改 | 共享工具参数声明别名与工厂 |
| `agent-gateway/src/agent_gateway/services/mcp/server_memory.py` | 修改 | 统一热层未就绪守卫 helper |
| `agent-gateway/src/agent_gateway/cli/{quality_contract,runtime_contracts,memory_contract}.py` | 修改 | 从 conventions 读取日志/健康字段 |
| `agent-gateway/src/agent_gateway/llm/client.py` | 修改 | 同步/异步公共重试循环 helper |
| `utility/Sources/Core/FileSupport.swift` | 新建 | relativePath、sha256、目录统计与占位符正则 |
| `utility/Sources/Core/GatewayConfigWriter.swift` | 修改 | `merge` 委托 `ConfigValue.merging` |
| `utility/Sources/Core/{PromptCatalog,PromptManager}.swift` | 修改 | 复用共享占位符解析器 |
| `utility/Sources/Core/Archive/{ArchiveExternal,ConfigArchive}.swift`、`SetupInstaller.swift`、`ExportModel.swift` | 修改 | 复用共享文件工具 |
| `utility/scripts/contract_cli.py`、`agent-gateway/scripts/_common.py` | 增强档新建 | 降低脚本层重复入口与通用调用 |

## 依赖图

```mermaid
flowchart TD
    T1[任务1 配置默认值] --> CP1[检查点A]
    T2[任务2 图解析器 helper] --> CP1
    T3[任务3 备份 helper] --> CP1
    T4[任务4 快照重复块] --> CP1
    T5[任务5 实体恢复 helper] --> CP1
    T6[任务6 MCP 参数与守卫] --> CP1
    CP1 --> T7[任务7 契约字段]
    CP1 --> T8[任务8 Swift 配置与文件工具]
    CP1 --> T9[任务9 LLM 重试循环]
    T7 --> T10[任务10 脚本骨架增强]
    T8 --> T10
    T9 --> T10
```

## 任务

### 任务 1：配置默认值单一来源

**文件**

- 新建：`agent-gateway/src/agent_gateway/core/config_defaults.py`
- 修改：`agent-gateway/src/agent_gateway/core/config_schema.py:411-505,1124-1465`
- 修改：`agent-gateway/src/agent_gateway/services/retrieval/tuning.py:16-100`
- 修改：`agent-gateway/src/agent_gateway/services/retrieval/pipeline.py:39-54`
- 修改：`agent-gateway/src/agent_gateway/services/search/engine_config.py:37-110`
- 修改：`agent-gateway/src/agent_gateway/services/quality/config.py:44-79`
- 测试：`agent-gateway/tests/test_config_contract.py`、`test_retrieval_tuning.py`、`test_engine_config.py`、`test_quality_config.py`、`test_architecture.py`

**接口**

- 产出：`RETRIEVAL_DEFAULTS: dict[str, JsonValue]`、`RETRIEVAL_SCHEMA_ONLY_KEYS`、`SEARCH_ENGINE_DEFAULTS: dict[str, dict[str, Any]]`、`SEARCH_ORDER_DEFAULTS: dict[str, tuple[str, ...]]`、`SEARCH_RUNTIME_DEFAULTS: dict[str, Any]`、质量四组默认常量（`QUALITY_LLM_DEFAULTS`、`QUALITY_RULE_DEFAULTS`、`QUALITY_CACHE_DEFAULTS`、`QUALITY_OBSERVE_DEFAULTS`）
- 消费：`config_schema._add_retrieval_keys/_add_search_keys/_add_quality_keys`、`tuning._DEFAULTS`、`pipeline._DEFAULT_STOPWORDS`、`engine_config.DEFAULT_ENGINES/DEFAULT_ORDER/SearchRuntime`、quality dataclass 默认值

**验收**

- [ ] `config_schema` 不再包含手写检索/搜索/质量默认值字面量
- [ ] 运行时 `tuning._DEFAULTS` 与 schema 的公共检索默认值逐键逐值一致，stopwords 同一对象源
- [ ] 既有契约导出与配置测试输出字节不变

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_config_contract tests.test_retrieval_tuning tests.test_engine_config tests.test_quality_config tests.test_architecture -v`
- 期望：全部 PASS；`PYTHONPATH=src .venv/bin/python -m agent_gateway.cli.minod --check-config-schema` 输出无缺失键；`PYTHONPATH=src .venv/bin/python -m agent_gateway.cli.minod --check-contracts` 通过

**依赖 / 规模**：无 / M

- [ ] 步骤 1：在 `core/config_defaults.py` 录入现有默认值，不改变值
- [ ] 步骤 2：写失败测试 `test_config_defaults_match_runtime`，断言 schema 与运行时默认值一致
- [ ] 步骤 3：修改 `config_schema`、`tuning`、`pipeline`、`engine_config`、`quality/config` 导入共享常量
- [ ] 步骤 4：运行验证命令并确认契约无 diff
- [ ] 步骤 5：提交前等待用户确认

### 任务 2：图解析器公共 tree-sitter helper

**文件**

- 新建：`agent-gateway/src/agent_gateway/services/graph/parsers/common.py`
- 修改：`parsers/{java,kotlin,python,swift,typescript,objc}.py`（重复 helper 区域）
- 测试：`agent-gateway/tests/graph/test_parsers.py`、`test_parsers_{java,kotlin,objc,ts}.py`、`test_regressions.py`

**接口**

- 产出：`text(source, node) -> str`、`compact(text) -> str`、`position(node) -> ...`、`named(node, *kinds) -> list[...]`、`same_node(a, b) -> bool`、`header(...)`；行为与原各文件逐字实现相同
- 消费：各语言解析器导入 `common` 并删除本地同名 helper

**验收**

- [ ] 6 个解析器不再定义重复的 `_text`/`_compact`/`_position`/`_named`/`_same_node`/`_header`
- [ ] 各语言解析器测试与回归测试全部通过
- [ ] `tests/graph` 解析输出符号、边、引用数量与修改前一致

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.graph.test_parsers tests.graph.test_parsers_java tests.graph.test_parsers_kotlin tests.graph.test_parsers_objc tests.graph.test_parsers_ts tests.graph.test_regressions -v`
- 期望：全部 PASS

**依赖 / 规模**：无 / M

- [ ] 步骤 1：从 5 份逐字实现抽取 `common.py`，先用原函数签名包装验证
- [ ] 步骤 2：逐个替换解析器辅助函数，保留语言专属逻辑
- [ ] 步骤 3：运行 parser 测试与全量 graph 测试
- [ ] 步骤 4：检查 `git diff --stat` 无意外格式化改动

### 任务 3：SQLite 备份 helper 统一

**文件**

- 新建：`agent-gateway/src/agent_gateway/services/memory/backup.py`
- 修改：`agent-gateway/src/agent_gateway/services/memory/store.py:447-538`
- 修改脚本：`scripts/{backfill_fact_embeddings,backfill_memory_anchors,backfill_memory_facts,migrate_memory_self,reconcile_memory_facts,review_entity_merges,memory_centroids,memory_edges_v4,backfill_project,backfill_cold_fact}.py`
- 测试：`agent-gateway/tests/test_memory_backfill.py`、`test_anchors_migration.py`、`test_cold_fact_backfill.py`，新增 `tests/test_memory_backup.py`

**接口**

- 产出：`backup_via_connection(connection, source, prefix, *, suffix='sqlite', once=False) -> Path`；`backup_database(db_path, prefix, *, timeout=5.0, once=False, suffix='sqlite') -> Path`
- 消费：`store._backup_before_upgrade*` 改为按 `(target_version, prefix)` 表驱动调用；脚本删除本地 `_backup` 并调用 `backup_database`

**验收**

- [ ] `store.py` 的 v4-v9 迁移备份改为一张版本表，行数显著减少且触发条件不变
- [ ] 所有脚本备份文件名前缀、时间戳冲突后缀与 timeout 行为保持不变
- [ ] 备份失败时不继续写库，失败行为与原实现一致

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_memory_backup tests.test_memory_backfill tests.test_anchors_migration tests.test_cold_fact_backfill -v`
- 期望：全部 PASS；检查旧前缀文件生成与二次运行幂等

**依赖 / 规模**：无 / L

- [ ] 步骤 1：写 `test_memory_backup` 覆盖首次备份、同前缀去重、冲突后缀、失败不覆盖
- [ ] 步骤 2：实现 `backup.py` 两个入口，统一 `VACUUM INTO` 与错误传播
- [ ] 步骤 3：替换 `store.py` 与各脚本，逐脚本核对 timeout 与前缀
- [ ] 步骤 4：跑定向测试与全量 gateway 测试
- [ ] 步骤 5：提交前等待用户确认

### 任务 4：快照导出重复客户端初始化与 manifest 写盘

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/memory/snapshot.py:978-1007,1050,1190-1226`
- 测试：`agent-gateway/tests/test_memory_snapshot.py`

**接口**

- 产出：`_prepare_clients(cold_path, cold_client, hot_path, hot_client) -> dict[str, tuple[Any, bool]]`、`_persist_manifest(target, manifest, *, status=None, error_code=None) -> None`
- 消费：`export_snapshot` 的恢复/新建两分支共用客户端初始化与 manifest 写盘

**验收**

- [ ] `if manifest is not None` 与 `else` 不再各写一份客户端初始化循环
- [ ] manifest 状态写入的 6 处统一为一个 helper
- [ ] 快照导出/恢复/续跑/锁定测试全部通过

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_memory_snapshot -v`
- 期望：全部 PASS

**依赖 / 规模**：无 / S

- [ ] 步骤 1：提取客户端初始化到分支前，运行快照测试确认无行为变化
- [ ] 步骤 2：抽取 `_persist_manifest` 并替换 6 处写盘
- [ ] 步骤 3：运行快照测试与 mypy

### 任务 5：实体 reopen 元数据 helper 合并

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/memory/entities.py:389-421,812-838`
- 测试：`agent-gateway/tests/test_entities.py`、`test_anchor_write.py`、`test_schema_v6.py`

**接口**

- 产出：`_reopened_meta(existing, evidence_items, now, dropped=None) -> dict[str, Any]`；`_reopen_fact_meta` 在返回前调用 `_apply_fact_meta(meta, columns)`，`_restore_edge_meta` 保持直接 `json.dumps(meta)`，差异显式保留
- 消费：`merge_fact`、`restore_fact_evidence`

**验收**

- [ ] 两处共享历史归档、reopen_count、reopened_at、evidence 去重逻辑
- [ ] `_reopen_fact_meta` 的列过滤与 `_restore_edge_meta` 无列过滤行为保持不变
- [ ] 实体恢复与事实冲突测试通过

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_entities tests.test_anchor_write tests.test_schema_v6 -v`
- 期望：全部 PASS

**依赖 / 规模**：无 / S

- [ ] 步骤 1：写回归断言锁定两种返回 metadata 的列字段差异
- [ ] 步骤 2：抽取 `_reopened_meta`，调用方保持原过滤策略
- [ ] 步骤 3：运行定向测试

### 任务 6：MCP 工具参数别名与热层守卫

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/mcp/server_tools.py:74-326,330+`
- 修改：`agent-gateway/src/agent_gateway/services/mcp/server_memory.py:154,181,729,812,884`
- 测试：`agent-gateway/tests/test_mcp_tool_schema_parity.py`、`test_mcp_server_wiring.py`、`test_mcp_handler_registry.py`

**接口**

- 产出：模块级 `Annotated` 参数别名（`ProjectParam`、`TaskParam`、`SubsystemParam`、`TaskTypeParam`、`TicketParam`、`LanguageParam`、`InteractionParam`、`SessionIdParam`、`RoleParam`、`EpisodeIdParam`）与 `_require_hot_memory()` 响应 helper
- 消费：`remember`/`remember_batch`/`recall` 参数声明；`server_memory` 5 处热层守卫

**验收**

- [ ] 三个工具生成的 `inputSchema` 与修改前完全一致（字段名、描述、枚举、默认值、required 一致）
- [ ] 热层未就绪响应文本、错误码、`retry_after_seconds` 与原 5 处一致
- [ ] 相关 MCP schema/wiring 测试通过

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_mcp_tool_schema_parity tests.test_mcp_server_wiring tests.test_mcp_handler_registry -v`
- 期望：全部 PASS；如别名不被 FastMCP 展开，改为共享 `Field` 描述常量而保留参数声明，不修改契约

**依赖 / 规模**：无 / M

- [ ] 步骤 1：在测试中固定当前 `remember`/`remember_batch`/`recall` 的 schema 快照
- [ ] 步骤 2：抽参数别名并替换三处参数声明，重跑 schema 测试
- [ ] 步骤 3：新增 `_require_hot_memory()` 并替换 5 处守卫
- [ ] 步骤 4：运行 MCP 定向测试与全量测试

### 任务 7：契约字段从 conventions 引用

**文件**

- 修改：`agent-gateway/src/agent_gateway/core/conventions.py:666-787`
- 修改：`agent-gateway/src/agent_gateway/cli/quality_contract.py:264-308`
- 修改：`agent-gateway/src/agent_gateway/cli/runtime_contracts.py:62-71`
- 修改：`agent-gateway/src/agent_gateway/cli/memory_contract.py:315-367`
- 修改：`agent-gateway/src/agent_gateway/services/mcp/server.py:1497-1506`
- 测试：`agent-gateway/tests/test_contracts.py`、`test_extended_contracts.py`、`test_conventions.py`、`test_runtime_contracts.py`

**接口**

- 产出：`conventions.py` 暴露日志/健康字段常量或读取函数（如 `log_fields(event) -> list[str]`、`health_quality_fields() -> list[str]`）
- 消费：各 CLI 契约模块与 `server.py` 的 schedules 响应引用同一来源，不再写字面量数组

**验收**

- [ ] 契约模块不再出现重复的 quality/graph/schedule 日志字段数组
- [ ] `contracts/*.json` 导出结果逐字节不变
- [ ] 契约测试与 `--check-contracts` 通过

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_contracts tests.test_extended_contracts tests.test_conventions tests.test_runtime_contracts -v`
- 期望：全部 PASS；`PYTHONPATH=src .venv/bin/python -m agent_gateway.cli.minod --check-contracts` 通过

**依赖 / 规模**：任务 1 / M

- [ ] 步骤 1：在 `conventions.py` 增加字段访问 helper，保持返回值顺序一致
- [ ] 步骤 2：替换各契约模块字面量数组
- [ ] 步骤 3：运行契约测试与 `--check-contracts`

### 任务 8：Swift 配置合并与文件/占位符工具收敛

**文件**

- 新建：`utility/Sources/Core/FileSupport.swift`
- 修改：`utility/Sources/Core/GatewayConfigWriter.swift:183-197`
- 修改：`utility/Sources/Core/PromptCatalog.swift:71,142-151`
- 修改：`utility/Sources/Core/PromptManager.swift:341-350,409`
- 修改：`utility/Sources/Core/Archive/ArchiveExternal.swift:64-70`
- 修改：`utility/Sources/Core/Archive/ConfigArchive.swift:873-918`
- 修改：`utility/Sources/App/Setup/SetupInstaller.swift:269-278`
- 修改：`utility/Sources/App/Export/ExportModel.swift:130-155`
- 测试：`utility/Tests/UtilityTests/{ConfigValueTests,PromptCatalogTests,ArchiveSchemaTests,SetupProbeTests}.swift`，新增 `FileSupportTests.swift`

**接口**

- 产出：`enum FileSupport { static func relativePath(of:root:) -> String; static func sha256(_:) throws -> String; static func stats(of:) -> (files: Int, bytes: Int) }`；`PromptPlaceholders.parse(in:) -> [String]` 与共享 `NSRegularExpression`
- 消费：`ConfigArchive`、`ArchiveExternal`、`SetupInstaller`、`ExportModel`、`PromptCatalog`、`PromptManager`；`GatewayConfigWriter.merge` 改为 `(existing ?? .object([:])).merging(updates, dynamicMapPaths: [])`

**验收**

- [ ] `GatewayConfigWriter.merge` 不再保留独立递归合并实现，空值/非 object/动态键行为与旧实现一致
- [ ] 占位符解析、相对路径、SHA-256、目录统计各只有一份实现
- [ ] `swift test` 与 `bash scripts/run-tests.sh` 通过

**验证**

- 命令：`swift test` 与 `bash scripts/run-tests.sh`
- 期望：全部通过；`python3 scripts/check-dynamic-access.py` 无新增命中

**依赖 / 规模**：无 / M

- [ ] 步骤 1：新增 `FileSupport.swift` 与对应测试，锁定路径边界、符号链接与哈希分块行为
- [ ] 步骤 2：替换 `relativePath`、`sha256`、`stats` 调用点
- [ ] 步骤 3：抽出占位符正则与解析函数并替换
- [ ] 步骤 4：让 `GatewayConfigWriter.merge` 委托 `ConfigValue.merging`，跑配置/工作区测试
- [ ] 步骤 5：运行 `bash scripts/run-tests.sh`

### 任务 9：LLM 同步/异步重试循环收敛

**文件**

- 修改：`agent-gateway/src/agent_gateway/llm/client.py:553-636,731-805`
- 测试：`agent-gateway/tests/test_llm_client_stability.py`、`test_llm_body.py`

**接口**

- 产出：`_log_attempt_failure` 既有接口复用；新增 `_finish_attempt(...)` 或 `_run_attempt_loop` 收束日志/延迟/返回；同步与异步只负责单次请求和 sleep
- 消费：`_run_sync_chat`、`achat`

**验收**

- [ ] 两条路径的日志事件名、字段、重试次数、延迟策略与失败返回保持完全一致
- [ ] 同步与异步测试全部通过
- [ ] `mypy` 对 `llm/client.py` 无新错误

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_llm_client_stability tests.test_llm_body -v`；`.venv/bin/mypy src/agent_gateway/llm/client.py`
- 期望：全部 PASS

**依赖 / 规模**：任务 7 / M

- [ ] 步骤 1：在测试中覆盖可重试失败、不可重试失败、两次尝试成功与未配置四种路径
- [ ] 步骤 2：抽公共 attempt 记录/延迟函数，同步与异步只保留 I/O 差异
- [ ] 步骤 3：运行定向测试与全量 gateway 测试

### 任务 10：脚本层骨架收敛（增强档）

**文件**

- 新建：`utility/scripts/contract_cli.py`
- 修改：`utility/scripts/gen-{config-schema,conventions,domain-contracts,graph-protocol,memory-contract,runtime-contract,tool-catalog}.py`、`check-{contracts,data-contract,gateway-entries,graph-contract,prompts-contract}.py`
- 新建：`agent-gateway/scripts/_common.py`
- 修改：`agent-gateway/scripts/{calibrate_thresholds,e2e_recall_shapes,episode_generalize,episode_sandbox,eval_retrieval,export_annotation_set}.py` 的 JSON-RPC 调用

**接口**

- 产出：`contract_cli.require_contract_version`、`resolve_contract_path`、`run_generator`、`run_checker`；`_common.call_tool` / `call_jsonrpc` / `default_db`
- 消费：各脚本只保留 `render()` 或单项校验函数

**验收**

- [ ] 生成器与检查器输出、退出码不变
- [ ] `gen-contracts.py --check`、`check-contracts.py` 全部通过
- [ ] 删除的样板函数不再在各脚本重复定义

**验证**

- 命令：`python3 scripts/check-contracts.py && python3 scripts/gen-contracts.py --check && bash scripts/run-tests.sh`
- 期望：通过；gateway 侧 `PYTHONPATH=src .venv/bin/python -m unittest tests.test_annotation_scripts -v`

**依赖 / 规模**：任务 7、8、9 / M

- [ ] 步骤 1：先收敛 utility 生成器公共 CLI 与检查器入口，跑契约检查
- [ ] 步骤 2：收敛 gateway 脚本 JSON-RPC helper，跑对应脚本测试
- [ ] 步骤 3：运行两仓全量验证

## 检查点

### 检查点 A（任务 1-6 后）

- [ ] gateway 定向测试与全量 unittest 通过
- [ ] `--check-contracts`、`--check-config-schema`、`mypy`、`ruff` 通过
- [ ] 核心默认值、解析器输出、备份文件命名与快照行为无变化

### 检查点 B（任务 7-9 后）

- [ ] 契约 JSON 与 `Sources/Gateway/*.json` 无 diff
- [ ] `swift build`、`swift test`、`bash scripts/run-tests.sh` 通过
- [ ] LLM 稳定性测试覆盖超时、重试、未配置路径

## 未覆盖输入类

| 输入或条件 | 期望行为 | 对应测试任务 |
|---|---|---|
| 空配置/缺失可选段 | 默认值仍来自同一来源，schema 与运行时一致 | 任务 1 |
| 无 tree-sitter grammar | 对应语言解析器降级，其他语言不受影响 | 任务 2 |
| 已有同名备份文件 | 不覆盖旧备份，返回既有备份或冲突后缀 | 任务 3 |
| 快照 manifest 为空/损坏 | 返回原有 `snapshot_invalid` / 缺失错误 | 任务 4 |
| 历史 metadata 带未知键 | reopen 后保留未知键，fact 列过滤行为不变 | 任务 5 |
| MCP 工具参数缺省/显式 None | inputSchema 与现有默认值、nullable 行为一致 | 任务 6 |
| 未知契约事件 | conventions 读取抛错或按既有约定返回，不静默生成错误字段 | 任务 7 |
| 配置值为空对象/非对象 | 合并结果与旧递归实现一致 | 任务 8 |
| LLM 不可重试错误与第二次成功 | 重试次数、日志事件与失败 kind 一致 | 任务 9 |

## 风险与回滚

| 风险 | 影响 | 缓解 | 回滚 |
|---|---|---|---|
| core 默认值模块引入循环依赖 | gateway 启动/测试失败 | 先跑 `test_architecture`；仅 `core` 与 `services` 单向导入 | `git -C agent-gateway restore -- src/agent_gateway/core/config_defaults.py src/agent_gateway/core/config_schema.py src/agent_gateway/services/retrieval/tuning.py src/agent_gateway/services/search/engine_config.py src/agent_gateway/services/quality/config.py`，判据为架构测试或导入错误 |
| 解析器 helper 合并改变节点/位置边界 | 图索引结果变化 | 逐函数等价替换，先跑全部 graph 测试 | 按失败语言恢复对应 parser 文件并重跑 `tests/graph` |
| 备份 helper 改动命名/去重语义 | 迁移前无备份或覆盖旧备份 | 新测试覆盖前缀、时间戳、冲突后缀、失败 | 恢复 `store.py` 与相关脚本并删除 `backup.py`（移入废纸篓），用 `.pre-v*` 旧备份核对 |
| FastMCP 不展开 `Annotated` 别名 | MCP schema 变化 | 先写 schema 快照测试；失败则退回共享描述常量方案 | `git -C agent-gateway restore -- src/agent_gateway/services/mcp/server_tools.py src/agent_gateway/services/mcp/server_memory.py` |
| 契约字段引用改变导出 JSON 顺序 | 宿主契约校验失败 | `--check-contracts` 字节比对作为门禁 | 恢复对应 `cli/*_contract.py` 与 `server.py`，判据为 `--check-contracts` 失败 |
| Swift 合并委托改变边界语义 | 设置保存/工作区往返失败 | 保留 `ConfigValueTests` 与 `e2e-settings.sh` 门禁 | `git -C utility restore -- Sources/Core/GatewayConfigWriter.swift Sources/Core/ConfigValue.swift`，判据为 `swift test` 或 `e2e-settings.sh` 失败 |
| LLM 重试收敛改变日志或次数 | 可观测性/重试预算漂移 | 先锁定 4 条路径测试 | 恢复 `llm/client.py`，判据为 `test_llm_client_stability` 失败 |

## 开放问题

- 无。增强档任务 10 不阻塞 MVP/完整版批准。

## 批准记录

- 状态：已执行（用户指令：开始，改完 review，端到端隔离验证）
- 批准人：用户
- 批准时间：2026-12-23

## 执行记录（2026-12-23）

- T1-T9 已实现；独立审查发现并修复：`backup_database` 缺失库先校验再连接、`once+full_name` 去重模式、`store.connect` 迁移备份改用统一 helper、`load_runtime` 默认值与常量同源、tuning 默认值深拷贝、备份测试补齐。
- gateway：定向 454 tests + 补跑 130 tests OK；mypy 395 文件通过；ruff 全通过；`--check-config-schema` / `--check-contracts` 通过；`check_overfitting.py` 0 findings。
- utility：`bash scripts/run-tests.sh` 全部通过（266 Swift tests，架构/契约/i18n/动态访问/过拟合门通过）；`e2e-isolated.sh`、`e2e-settings.sh` 隔离 HOME 通过且生产配置哈希未变。
- T10 脚本层骨架收敛：utility 新增 `scripts/contract_cli.py`，8 个契约生成器与 5 个检查器复用版本/路径/生成/校验骨架；gateway 新增 `scripts/_common.py`，6 个运维脚本统一 JSON-RPC 调用（含 SSE 解析、isError、重试）。新增 `tests/test_script_common.py`。
- T10 验证：utility 全部 `check-*.py` 与 `gen-contracts.py --check` 通过；`bash scripts/run-tests.sh` 全通过；gateway 全量 unittest `1567 tests OK (skipped=1)`、ruff、mypy 397 文件、`--check-config-schema` / `--check-contracts`、overfitting 门通过。
- 未提交。
