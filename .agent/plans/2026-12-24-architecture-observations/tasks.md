# 四项架构观察项与多租户角色化架构任务清单

路径约定：gateway 文件相对 `agent-gateway/`，utility 文件相对 `utility/`；验证命令在对应仓库根执行。阶段是实施顺序，不是分次发布；最终一次交付，不保留旧路径、开关或兼容 shim。每个任务完成后保持现有测试通过；提交须用户明确授权。

- [ ] A1 架构契约、角色边界与设计落盘（依赖：无，规模：S）
- [ ] A2 跨仓入口/运行态/数据/可观测性契约（依赖：A1，规模：M）
- [ ] A3 可观测性规范与日志脱敏基线（依赖：A1，规模：S）
- [ ] A4 隔离夹具、故障注入与架构守卫（依赖：A2,A3，规模：M）
- [ ] B1 `TenantContext`/`TenantResolver` 与租户根（依赖：A4，规模：M）
- [ ] B2 `StorageLayout`/`MemoryTuning` 与配置访问器（依赖：B1，规模：M）
- [ ] B3 记忆/检索/脚本配置去导入快照（依赖：B2，规模：M）
- [ ] B4 proxy/quality 租户配置与 usage 存储必要改造（依赖：B2，规模：M）
- [ ] B5 运行期配置回归、双租户隔离与静态守卫（依赖：B3,B4，规模：M）
- [ ] C1 `MemoryRuntime`、领域服务 API 与租户注册表（依赖：B5，规模：M）
- [ ] C2 内部 IPC 协议、传输、错误/背压与流式进度（依赖：B1,C1，规模：M）
- [ ] C3 `memory-worker` 进程入口与健康（依赖：C2，规模：M）
- [ ] C4 `scheduler-worker` 进程入口、租约与状态（依赖：C2，规模：M）
- [ ] C5 `gateway-edge` 进程入口、租户解析与路由迁移（依赖：C3,C4，规模：M）
- [ ] C6 移除 `server_app` 单进程装配与旧入口（依赖：C5，规模：M）
- [ ] C7 utility 多角色监督与健康聚合（依赖：C5,C6，规模：M）
- [ ] D1 `sync_store`/`scheduler_state` 与数据契约同步（依赖：C3，规模：M）
- [ ] D2 投影映射、事务与 `link.py` 去吞异常（依赖：D1，规模：M）
- [ ] D3 outbox-first 写路径与物理删除 tombstone（依赖：D2，规模：M）
- [ ] D4 memory-worker 消费/全量扫描/调度与 CLI（依赖：D3,C4，规模：M）
- [ ] D5 双写故障注入/崩溃/竞态/双租户测试（依赖：D4，规模：M）
- [ ] E1 `WorkspaceState` 与 `TerminalBackendProtocol`（依赖：C7，规模：S）
- [ ] E2 `WorkspaceDocumentController` 抽取（依赖：E1，规模：M）
- [ ] E3 `WorkspaceSessionRuntime` 与通知组件（依赖：E2，规模：M）
- [ ] E4 `WorkspaceMeshService`/命令路由/协议轮询（依赖：E3，规模：M）
- [ ] E5 `WorkspaceWindowRouter`/Coordinator 与删除旧类（依赖：E4，规模：M）
- [ ] E6 Workspace 测试、CLI 回归与文档同步（依赖：E5，规模：M）
- [ ] F1 聚合状态/指标端点与 `runtime status` CLI（依赖：D5,C7，规模：M）
- [ ] F2 可观测性验收、故障演练与运维文档（依赖：F1,E6，规模：M）
- [ ] G1 独立 Review 1（架构/租户/契约/安全）与修复（依赖：F2，规模：M）
- [ ] G2 独立 Review 2（一致性/故障/观测/性能）与修复（依赖：G1，规模：M）
- [ ] G3 隔离端到端验证（双租户/故障/宿主/Workspace）（依赖：G2，规模：M）
- [ ] G4 全量门禁、契约文档同步与状态记录（依赖：G3，规模：M）

## A1 架构契约、角色边界与设计落盘

**文件**

- 新建：`agent-gateway/docs/architecture.md`、`utility/.agent/plans/2026-12-24-architecture-observations/reviews/`（目录）
- 修改：`agent-gateway/docs/contracts.md`、`agent-gateway/CLAUDE.md`、`agent-gateway/README.md`、`agent-gateway/README.zh.md`、`utility/.claude/docs/architecture/python-runtime.md`、`utility/.claude/docs/architecture/contracts.md`、`utility/.claude/CLAUDE.md`

**接口**

- 产出：角色拓扑与职责表：`gateway-edge`、`memory-worker`、`scheduler-worker`、独立 `token-proxy`；说明 edge 无领域存储、memory-worker 独占租户存储、scheduler-worker 仅经 IPC 调任务、本地 supervisor 与多租户外部编排两种部署。
- 产出：`TenantContext(tenant_id, user_id, root)` 数据模型与解析扩展点；Qdrant 唯一事实源、outbox-first 语义、`memory_sync.sqlite`/`scheduler_state.sqlite` 文件所有权；可观测性基线章节与 Review 守则。

**验收**

- [ ] 文档明确角色边界、禁止依赖、单进程不再是架构前提、默认本地租户兼容路径与多租户部署拓扑
- [ ] 文档明确 quality/token_proxy 只做必要改造的边界与不新增用户配置键
- [ ] 文档给出阶段门禁、Review 1/2 范围与隔离端到端验证入口

**验证**

- 命令：`python3 scripts/check-doc-contracts.py`（按仓库实际脚本位置）；Markdown 结构人为复核
- 期望：全部通过；无占位符/未决项

**依赖 / 规模**：无 / S

- [ ] 步骤 1：核对现状文档与角色代码证据
- [ ] 步骤 2：写角色边界、租户边界、一致性、观测性章节并更新受管文档
- [ ] 步骤 3：运行文档契约检查

## A2 跨仓入口/运行态/数据/可观测性契约

**文件**

- 修改：`src/agent_gateway/cli/contracts.py`、`src/agent_gateway/cli/runtime_contracts.py`、`src/agent_gateway/core/storage.py`、`contracts/entries.json`、`contracts/runtime/*.json`、`contracts/data.json`、`contracts/observability.json`（新建）
- 修改：`utility/Sources/Core/Constants.swift`（`GatewayEntry` 目标角色常量定义，最终切换与 C7 同批）、`utility/Sources/Gateway/*.json`（生成副本）、`utility/scripts/gen-contracts.py`（若生成器需支持新角色键）、`utility/Sources/Gateway/` 生成常量
- 测试：`tests/test_contracts.py`、`tests/test_runtime_contracts.py`、`tests/test_data_contract.py`、`tests/test_observability_contract.py`、`Tests/UtilityTests/GatewayDomainContractTests.swift`

**接口**

- 产出：角色入口契约规格与生成器支持：`gatewayEdge`、`memoryWorker`、`schedulerWorker`、`tokenProxy`、`summarize`、`graphIndexer`、`memorySnapshot`；`contracts/entries.json` 的最终条目切换与旧 `server` 移除在 C6 与模块落地同批原子完成，A2 只锁定与测试角色清单规则。
- 产出：运行态契约 `runtime/gateway-edge.json`、`runtime/memory-worker.json`、`runtime/scheduler-worker.json`、`runtime/token-proxy.json`，包含 service、health path、启动/就绪信号、停止超时；`DATA_FILES` 增加 `data/memory_sync.sqlite`、`data/scheduler_state.sqlite` 与运行态 socket/状态文件规则；`observability.json` 定义健康/状态/指标/日志事件字段与脱敏白名单。
- 产出：utility `GatewayEntry` 目标角色常量定义与宿主契约测试；最终移除 `server` 与运行入口切换在 C6/C7 同批完成。

**验收**

- [ ] `contracts/*.json` 导出一致，`--check-contracts` 通过；数据/观测/运行态契约可被测试读取
- [ ] data 契约双仓一致，新增数据文件被归档策略覆盖且无遗漏
- [ ] 角色入口清单规则与生成器测试通过，A2 结束时旧 `server` 仍可用，C6/C7 完成最终切换

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m agent_gateway.cli.minod --export-contracts`；`PYTHONPATH=src .venv/bin/python -m agent_gateway.cli.minod --check-contracts`；`python3 scripts/gen-contracts.py`；`python3 scripts/gen-contracts.py --check`；`python3 scripts/check-contracts.py`；`python3 scripts/check-data-contract.py`；`PYTHONPATH=src .venv/bin/python -m unittest tests.test_contracts tests.test_runtime_contracts tests.test_data_contract tests.test_observability_contract -v`；`swift test --filter GatewayDomainContractTests`
- 期望：全部 PASS；契约导出无差异

**依赖 / 规模**：A1 / M

- [ ] 步骤 1：写角色入口/数据/观测契约测试并确认失败
- [ ] 步骤 2：实现契约生成器与运行态/数据/观测契约
- [ ] 步骤 3：双仓导出、校验与生成物检查通过

## A3 可观测性规范与日志脱敏基线

**文件**

- 新建：`src/agent_gateway/core/observability.py`
- 修改：`src/agent_gateway/core/conventions.py`（如需共享错误码/字段常量）
- 测试：`tests/test_observability.py`（新建）、`tests/test_observability_redaction.py`（新建）

**接口**

- 产出：`LogEvent` 必填字段与事件名常量；`new_request_context(request_id, trace_id, tenant)`；`log_event(logger, event, **fields)`；`redact_fields` 白名单/禁止键；低基数指标注册与快照类型 `MetricSnapshot`。
- 产出：事件字典：请求、IPC、outbox、投影、扫描、调度、健康、配置、租户错误；禁止字段清单（记忆/查询正文、提示词、凭据、file content、Authorization、Cookie 等）。

**验收**

- [ ] 日志格式符合 JSON 行 schema，`request_id`/`trace_id`/`role`/`tenant_id` 在关联事件中传播
- [ ] 脱敏测试覆盖记忆正文、查询正文、API key、Authorization、文件内容，输出中不出现原始值
- [ ] 指标注册表拒绝高基数标签（tenant_id/user_id/query/source content），只允许角色/层/结果等低基数维度

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_observability tests.test_observability_redaction -v`
- 期望：PASS

**依赖 / 规模**：A1 / S

- [ ] 步骤 1：写 schema/脱敏/低基数测试并确认失败
- [ ] 步骤 2：实现 `core/observability.py` 与事件常量
- [ ] 步骤 3：运行定向测试与 mypy

## A4 隔离夹具、故障注入与架构守卫

**文件**

- 新建：`tests/support/tenant_fixtures.py`、`tests/support/process_fixtures.py`、`scripts/e2e_roles.py`（隔离环境启动/清理骨架）、`tests/test_architecture_roles.py`
- 修改：`tests/test_architecture.py`、`scripts/check-data-contract.py`（仅必要常量）
- 测试：`tests/test_tenant_context.py`（骨架）、`tests/test_process_supervision.py`（骨架）

**接口**

- 产出：隔离夹具创建临时 `HOME`/`GATEWAY_HOME`/`GATEWAY_CACHE`/`XDG_CONFIG_HOME`、两个静态 `TenantContext`、合成数据目录、mock LLM 上游、角色进程启动/等待/停止/日志捕获；禁止触碰真实路径的断言。
- 产出：故障注入 hook（Qdrant 写失败、SQLite 锁失败/损坏、IPC 延迟/断连/超时、进程 kill）；AST 守卫规则：依赖方向、模块级配置/租户/路径常量、edge 禁 import 存储、旧 `server` 入口禁令。

**验收**

- [ ] 隔离夹具在临时目录运行且退出清理临时文件；所有路径断言拒绝真实 `~/.config/utility`
- [ ] 架构守卫对旧违规夹具报错，对合规新角色边界通过
- [ ] `scripts/e2e_roles.py --help` 可运行并打印隔离环境计划，不启动真实服务

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_architecture tests.test_architecture_roles -v`；`PYTHONPATH=src .venv/bin/python scripts/e2e_roles.py --help`
- 期望：PASS；help 退出码 0

**依赖 / 规模**：A2,A3 / M

- [ ] 步骤 1：写架构违规夹具与隔离路径断言并确认失败
- [ ] 步骤 2：实现夹具、故障注入与守卫
- [ ] 步骤 3：运行守卫与夹具自测

## B1 `TenantContext`/`TenantResolver` 与租户根

**文件**

- 新建：`src/agent_gateway/core/tenant.py`
- 修改：`src/agent_gateway/core/config.py`（仅租户根解析辅助，完整访问器在 B2）
- 测试：`tests/test_tenant_context.py`

**接口**

- 产出：`@dataclass(frozen=True) TenantContext(tenant_id: str, user_id: str, root: str)`；`TenantContext.default_local() -> TenantContext`（调用时读取 `GATEWAY_HOME`/`GATEWAY_USER_ID`，导入期不读取）；`TenantResolver.resolve(request: RequestContext) -> TenantContext` 协议、`LocalTenantResolver` 与 `StaticTenantResolver`；`validate_tenant_root(root) -> str`（绝对路径、规范化、拒绝 `..`/跨根逃逸/文件路径）。
- 行为：缺失/非法租户身份返回 `tenant_invalid`，不回退默认租户；只有组合根显式构造的 `LocalTenantResolver` 才使用默认租户。

**验收**

- [ ] 导入 `core.tenant` 不读取 YAML/env、不创建目录、不访问 Qdrant
- [ ] 两个租户根规范化后互不包含、不共享路径；路径逃逸/空 tenant_id/空 root 被拒绝
- [ ] `default_local()` 兼容现有 `GATEWAY_HOME`/`GATEWAY_USER_ID` 解析，重复调用结果稳定

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_tenant_context -v`
- 期望：PASS

**依赖 / 规模**：A4 / M

- [ ] 步骤 1：写导入无副作用、路径逃逸、解析失败测试并确认失败
- [ ] 步骤 2：实现 `core/tenant.py` 与 resolver 协议
- [ ] 步骤 3：运行定向测试与 mypy

## B2 `StorageLayout`/`MemoryTuning` 与配置访问器

**文件**

- 修改：`src/agent_gateway/core/settings.py`、`src/agent_gateway/core/config.py`、`src/agent_gateway/core/memory_lifecycle.py`、`src/agent_gateway/core/config_schema.py`
- 测试：`tests/test_config_unified.py`、`tests/test_config_schema.py`、`tests/test_tenant_context.py`

**接口**

- 产出：纯常量（状态字段、掩码、`EPISODE_FIELD`、`PROCESSED_MAX_BIT`、错误文案）；`StorageLayout.from_config(context) -> StorageLayout`（qdrant_path、mem0_qdrant_path、model_tag、cold_collection、embedder_model、embedder_spec、embedder_dims、fastembed_cache_dir）；`MemoryTuning.from_config(context)`、`SummarySettings.from_config(context)`、`NotesSettings.from_config(context)`。
- 产出：`core.config.gateway_user_id(context)`、`notes_dir(context)`、`exclude_dirs(context)`、`note_extensions(context)` 及所需配置访问器；env→租户 YAML→默认优先级不变，`config_schema` 仍识别全部键。

**验收**

- [ ] `core.settings` 不再存在 `QDRANT_PATH`/`MODEL_TAG`/`COLD_COLLECTION`/`MEM0_QDRANT_PATH` 导入期常量
- [ ] 两个 `TenantContext` 生成不同路径/collection/用户/notes 配置；默认租户兼容现有默认值
- [ ] 导入后修改 env/YAML，下一次显式构造 layout/tuning 得到新值且旧对象不变

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_config_unified tests.test_config_schema tests.test_tenant_context -v`；`PYTHONPATH=src .venv/bin/python -m agent_gateway.cli.minod --check-config-schema`
- 期望：PASS；schema ok

**依赖 / 规模**：B1 / M

- [ ] 步骤 1：写导入无快照、双租户布局、优先级测试并确认失败
- [ ] 步骤 2：实现 dataclass 与 context 访问器，移除 settings 导入常量
- [ ] 步骤 3：运行定向测试、schema 检查与 mypy

## B3 记忆/检索/脚本配置去导入快照

**文件**

- 修改：`src/agent_gateway/core/embedder.py`、`services/memory/{hot,archive,lifecycle,consolidate,network_build}.py`、`services/memory/snapshot.py`、`services/retrieval/arms/{recall,associative}.py`、`services/retrieval/{autocalibrate,rebuild}.py`、`cli/minod.py`、`scripts/{backfill_episode,memory_brain_backfill,memory_centroids,memory_network_backfill}.py`
- 测试：`tests/test_config_unified.py`、`tests/test_memory_snapshot.py`、`tests/test_memory_write.py`、`tests/test_memory_episode.py`、`tests/test_memory_archive_relocate.py`、`tests/test_fact_extraction_input.py`、`tests/test_embedder_config.py`（如无则新建）

**接口**

- 消费：`StorageLayout.from_config(context)`、`MemoryTuning.from_config(context)`、`SummarySettings.from_config(context)`、`NotesSettings.from_config(context)`、`gateway_user_id(context)`。
- 产出：`hot.build_mem0_config(layout, summary, embedder) -> dict` 按租户构造；移除 `MEM0_CONFIG`、`heat_key(heat_max=HEAT_MAX)`、`_EDGE_EXPAND_SEEDS` 与所有模块级/默认参数配置；embedder/snapshot/rebuild/minod 入口显式解析 `TenantContext`，离线脚本默认本地租户。

**验收**

- [ ] 目标模块导入不读取配置、不创建客户端；embedder 无导入期模型/缓存/维度快照
- [ ] 归档/整理/衰减/阈值/热层重试/检索/notes 调参在下一轮或下一操作按新配置生效
- [ ] 两个租户 embedder cache、collection、notes、用户配置隔离；snapshot/rebuild/minod 对同一租户解析一致

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_config_unified tests.test_memory_snapshot tests.test_memory_write tests.test_memory_episode tests.test_memory_archive_relocate tests.test_fact_extraction_input -v`
- 期望：PASS

**依赖 / 规模**：B2 / M

- [ ] 步骤 1：写导入无快照与运行期调参测试并确认失败
- [ ] 步骤 2：改造 embedder/memory/retrieval/脚本为 context 驱动
- [ ] 步骤 3：运行定向测试与 mypy

## B4 proxy/quality 租户配置与 usage 存储必要改造

**文件**

- 修改：`src/agent_gateway/services/proxy/{proxy_config,proxy_protocol,proxy_response_note,proxy_rewrite,proxy_request_profiles,proxy_state,proxy_usage,usage_db,token_proxy}.py`、`src/agent_gateway/services/quality/{config,engines,service}.py`、`src/agent_gateway/cli/proxy_contract.py`、`src/agent_gateway/cli/quality_contract.py`
- 测试：`tests/test_proxy_config.py`、`tests/test_token_proxy.py`、`tests/test_claude_classifier.py`、`tests/test_quality_service.py`、`tests/test_quality_rest.py`、`tests/test_tenant_context.py`

**接口**

- 产出：`ProxyConfig.from_config(context)`/请求期 `get_proxy_config(context)`；`QualitySettings.from_config(context)`/请求期读取；usage DB 路径由 `TenantContext.root` 决定，表/记录带租户作用域，默认租户兼容现有路径。
- 行为：只做配置去快照、租户隔离、usage 存储隔离与结构化观测；不改变协议转换、`FINISH_REASON_MAP`、分类器模型路由、响应注记/剥离、规则注入、质量评分规则/阈值/响应字段。

**验收**

- [ ] 导入 proxy/quality 模块不读取配置；请求期配置变化在下一请求生效
- [ ] 两个租户 proxy/quality 配置与 usage 数据互不共享；默认租户行为与现有测试完全一致
- [ ] 协议/代理/质量现有行为测试全绿；日志含租户/请求关联且无正文/密钥

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_proxy_config tests.test_token_proxy tests.test_claude_classifier tests.test_quality_service tests.test_quality_rest tests.test_tenant_context -v`
- 期望：PASS

**依赖 / 规模**：B2 / M

- [ ] 步骤 1：写导入无副作用、双租户配置/usage 隔离测试并确认失败
- [ ] 步骤 2：迁移 proxy/quality 配置与 usage 路径到 context
- [ ] 步骤 3：跑现有行为回归与 mypy

## B5 运行期配置回归、双租户隔离与静态守卫

**文件**

- 修改/新建：`tests/test_config_reload_guard.py`（新建）、`tests/test_config_unified.py`、`tests/test_tenant_context.py`、`tests/test_architecture.py`
- 文档：`agent-gateway/CLAUDE.md`、`agent-gateway/docs/architecture.md`、`agent-gateway/docs/contracts.md`

**接口**

- 产出：AST 守卫禁止模块顶层读取 `core.config`/env 生成快照、禁止函数默认参数引用配置值、禁止模块级默认租户/用户/数据路径常量；双租户配置回归覆盖 settings/embedder/memory/retrieval/proxy/quality/scripts。

**验收**

- [ ] 守卫能对旧模式反例报错（`MEM0_CONFIG`、`heat_max=HEAT_MAX`、`_EDGE_EXPAND_SEEDS`、proxy/quality 快照），改造后通过
- [ ] 导入后改 YAML/env 的回归覆盖所有目标模块与脚本
- [ ] 文档说明启动布局冻结、运行期调参、租户隔离语义

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_config_reload_guard tests.test_config_unified tests.test_tenant_context tests.test_architecture -v`
- 期望：PASS

**依赖 / 规模**：B3,B4 / M

- [ ] 步骤 1：写静态违规夹具并确认失败
- [ ] 步骤 2：补运行期回归与文档
- [ ] 步骤 3：运行定向测试

## C1 `MemoryRuntime`、领域服务 API 与租户注册表

**文件**

- 新建：`src/agent_gateway/services/memory/runtime.py`、`src/agent_gateway/services/memory/service.py`、`src/agent_gateway/services/runtime/registry.py`
- 修改：`src/agent_gateway/services/mcp/server_rest_api.py`（迁出前适配）、`src/agent_gateway/core/runtime_state.py`
- 测试：`tests/test_memory_runtime.py`（新建）、`tests/test_memory_snapshot.py`

**接口**

- 产出：`MemoryRuntime(layout)` 显式 `start()`/`stop()`/`reopen_cold(layout)`/`get_hot_memory()`/`get_qdrant()`；启动失败有结构化错误与状态。
- 产出：`MemoryService(context, runtime)` 暴露记忆写/读/召回/图/锚点/摘要/归档/整理/快照领域方法（不依赖协议层），所有方法显式接收 context/runtime；`RuntimeRegistry.get(context)` 按角色/租户注册运行时，`close(context)` 清理。
- 行为：移除 `server.py` 导入期锁清理与冷层客户端创建；没有模块级默认租户/默认 runtime。

**验收**

- [ ] 导入运行时/服务/注册表无 Qdrant 客户端、无锁清理、无磁盘副作用
- [ ] 两个租户 runtime 各自持有/释放客户端，`reopen_cold` 可恢复；stop 后锁与连接释放
- [ ] 冷层初始化失败有可见状态，不静默退化为未解释的 `None`

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_memory_runtime tests.test_memory_snapshot -v`
- 期望：PASS

**依赖 / 规模**：B5 / M

- [ ] 步骤 1：写导入无副作用、双 runtime 启停/重开测试并确认失败
- [ ] 步骤 2：实现 `MemoryRuntime`、领域服务适配与注册表
- [ ] 步骤 3：运行定向测试与 mypy

## C2 内部 IPC 协议、传输、错误/背压与流式进度

**文件**

- 新建：`src/agent_gateway/services/ipc/{__init__,protocol,transport,client,server,errors}.py`
- 修改：`src/agent_gateway/core/conventions.py`（内部错误码映射常量）
- 测试：`tests/test_ipc_protocol.py`、`tests/test_ipc_transport.py`、`tests/test_ipc_backpressure.py`（新建）

**接口**

- 产出：`RpcRequest{request_id,trace_id,tenant: TenantContextDto,method,params,deadline_ms}`、`RpcResponse`、进度/错误帧；客户端 `call(method, params, context, timeout_s)` 与 `stream(...)`；服务端路由注册与取消。
- 传输：默认 Unix Domain Socket（`<tenant root>/run/`，权限 0700/0600），支持 HTTP loopback 供多机/多租户外部部署；连接 2 s、普通请求 30 s、长请求 600 s、帧 8 MB、每 worker 32 并发/每租户 4 重任务/队列 256。
- 错误：`ipc_timeout`、`ipc_cancelled`、`ipc_payload_too_large`、`overloaded`（含 `retry_after_ms`）、`worker_unavailable`、`tenant_invalid`、`ipc_protocol_error`；超限后续跑与重试契约。

**验收**

- [ ] 请求/响应/进度/取消/断连/超时/超大帧/满队列测试通过；错误分类稳定且可映射到外部错误
- [ ] 连接/并发/队列超限按预算拒绝或退避，无无界内存/任务堆积
- [ ] 服务端不读取进程级默认租户；缺 context 或租户与连接不一致被拒绝

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_ipc_protocol tests.test_ipc_transport tests.test_ipc_backpressure -v`
- 期望：PASS

**依赖 / 规模**：B1,C1 / M

- [ ] 步骤 1：写协议/超时/取消/超载测试并确认失败
- [ ] 步骤 2：实现协议、UDS/HTTP 传输、客户端与服务端
- [ ] 步骤 3：运行定向测试与 mypy

## C3 `memory-worker` 进程入口与健康

**文件**

- 新建：`src/agent_gateway/services/memory/worker.py`、`src/agent_gateway/services/memory/worker_rpc.py`（如拆分）
- 修改：`src/agent_gateway/cli/minod.py`、`src/agent_gateway/core/storage.py`（运行态文件规则）
- 测试：`tests/test_memory_worker.py`、`tests/test_memory_runtime.py`

**接口**

- 产出：同步 `main()` + `async serve()` 模块入口；启动参数/环境解析默认租户或显式 context；按租户构造 `MemoryRuntime`/`MemoryService`，注册内部 RPC 方法与健康/状态服务；写入/读取运行态文件（pid、socket、ready、version）。
- 行为：每租户单活跃 worker 锁（本地存储锁文件）；启动失败/锁冲突写结构化错误并退出非零；停止释放 Qdrant/图库/SQLite 连接与 socket；健康返回 `status/service/components` 与租户 runtime 状态。

**验收**

- [ ] 模块导入无配置读取/客户端创建；`python -c "from ...worker import main"` 无副作用
- [ ] 单 worker 启动/健康/停止；两个租户分别启动互不锁定；同一租户双 worker 启动第二个被拒绝且可观测
- [ ] 本地默认租户路径与旧数据兼容；停止后 socket/锁/运行态文件清理

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_memory_worker tests.test_memory_runtime -v`；隔离临时根启动 worker 并调用健康/IPC 冒烟
- 期望：PASS；冒烟 exit 0

**依赖 / 规模**：C2 / M

- [ ] 步骤 1：写导入无副作用、双租户启动/锁冲突/停止测试并确认失败
- [ ] 步骤 2：实现 worker 入口、RPC 注册、运行态文件与生命周期
- [ ] 步骤 3：运行定向测试与进程冒烟

## C4 `scheduler-worker` 进程入口、租约与状态

**文件**

- 新建：`src/agent_gateway/services/scheduler/{__init__,worker,jobs,leases}.py`、`src/agent_gateway/services/runtime/scheduler_runtime.py`
- 修改：`src/agent_gateway/services/memory/schedule_status.py`（租户作用域）
- 测试：`tests/test_scheduler_regression.py`、`tests/test_scheduler_worker.py`、`tests/test_mcp_rss_sampler.py`

**接口**

- 产出：`SchedulerRuntime(context, memory_client)` 显式 `start()`/`stop(timeout=2.0)`，任务目录覆盖 archive/consolidation/rss sampler/pending reconcile/warm hot/auto-calibrate/anchor refresh/auto rejudge；仅通过 `MemoryWorkerClient` 调领域任务。
- 产出：租约表 `scheduler_state.sqlite`（lease owner、TTL 60 s、心跳 15 s、job 状态），多实例竞争仅一个执行；`schedule_status(context)` 租户作用域；模块入口 `main()`/`serve()`、健康与运行态文件。

**验收**

- [ ] 重复 `start()` 不重复任务；`stop()` 2 s 内完成并取消全部 pending；任务异常隔离并记结构化日志
- [ ] 双实例竞争同一租户租约不同时执行；实例崩溃后租约到期被接管；两租户任务状态互不串用
- [ ] `/api/memory/schedules` 数据源适配后行为一致（路径由 edge 代理时在 C5 回归）

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_scheduler_regression tests.test_scheduler_worker tests.test_mcp_rss_sampler -v`
- 期望：PASS

**依赖 / 规模**：C2 / M

- [ ] 步骤 1：写重复 start/stop/租约竞争/接管测试并确认失败
- [ ] 步骤 2：实现 scheduler-worker 与 SchedulerRuntime
- [ ] 步骤 3：运行定向测试与进程冒烟

## C5 `gateway-edge` 进程入口、租户解析与路由迁移

**文件**

- 新建：`src/agent_gateway/services/edge/{__init__,server,app,routes,mesh_runtime,worker_client}.py`、`src/agent_gateway/services/rest/routes.py`
- 修改：`src/agent_gateway/services/mcp/server_*.py`（协议 handler 仅做转发/协议适配）、`src/agent_gateway/services/mcp/server_utils.py`、`src/agent_gateway/services/mesh/*`（按租户 runtime）
- 测试：`tests/test_edge_server.py`、`tests/test_server_rest.py`、`tests/test_memory_snapshot.py`、`tests/test_mesh_api.py`、`tests/test_test_mcp_http_surface.py`（按实际测试文件名）

**接口**

- 产出：同步 `main()`/`async serve()`，外部 MCP/REST/Mesh 端口与现有路由/工具集合；`TenantResolver` 在请求入口解析 context；memory/retrieval/graph/anchor/snapshot/schedule 路由经 `MemoryWorkerClient` 转发；无状态能力（LLM/prompt/read_url/search/quality）按 context 执行；prompt 缓存按租户 key。
- 产出：健康 `status`/`service` 兼容字段 + `components`/`ready` additive；运行态文件；MCP 进度通知桥接 IPC 流式进度；mesh registry/router 按租户实例隔离；不 import `services.memory` 存储实现、不持有 Qdrant/图库/同步库/调度器。

**验收**

- [ ] MCP 工具名称/schema、REST 路径/响应、Mesh 行为与迁移前一致；`contracts/api.json`/`tools.json` 校验通过
- [ ] 双租户静态 resolver 请求路由到各自 worker，prompt/mesh/quality/usage 状态隔离；缺失/非法租户拒绝
- [ ] edge 导入无领域初始化/磁盘/客户端副作用；AST 守卫确认不依赖领域存储实现

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_edge_server tests.test_server_rest tests.test_memory_snapshot tests.test_mesh_api tests.test_mcp_http_surface -v`；`PYTHONPATH=src .venv/bin/python -m agent_gateway.cli.minod --check-contracts`
- 期望：PASS；契约一致

**依赖 / 规模**：C3,C4 / M

- [ ] 步骤 1：记录迁移前路由/工具基线并写双租户转发测试
- [ ] 步骤 2：实现 edge 入口、租户解析、worker 客户端与路由迁移
- [ ] 步骤 3：运行定向测试、契约检查与架构守卫

## C6 移除 `server_app` 单进程装配与旧入口

**文件**

- 删除/重写：`src/agent_gateway/services/mcp/server_app.py`、`src/agent_gateway/services/mcp/server.py`、`src/agent_gateway/services/mcp/server_rest.py`、`src/agent_gateway/services/mcp/server_rest_api.py`（按迁移结果移除，不保留旧逻辑）
- 修改：`src/agent_gateway/cli/contracts.py`、`contracts/entries.json`、各脚本/测试 import 路径、`scripts/server.py`（改为启动新 edge 或删除）
- 测试：`tests/test_mcp_server_wiring.py`、`tests/test_architecture.py`、`tests/test_contracts.py`

**接口**

- 产出：入口只由 `gatewayEdge`/`memoryWorker`/`schedulerWorker` 等新模块提供；共享装配代码为薄函数；旧 `server_app`/`server.py` 单进程启动路径无引用。

**验收**

- [ ] 全仓无旧 `services.mcp.server`/`server_app` 导入与启动依赖；契约入口与模块路径一致
- [ ] 架构测试确认各角色入口可独立导入、无循环依赖、无旧单进程装配
- [ ] `summarize`/`graphIndexer`/`memorySnapshot` 适配 context 后基线测试通过

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_mcp_server_wiring tests.test_architecture tests.test_contracts -v`；`PYTHONPATH=src .venv/bin/python -m agent_gateway.cli.minod --check-contracts`
- 期望：PASS

**依赖 / 规模**：C5 / M

- [ ] 步骤 1：梳理全部旧入口引用并写禁令守卫
- [ ] 步骤 2：移除旧装配/入口并更新引用与契约
- [ ] 步骤 3：运行架构与契约测试

## C7 utility 多角色监督与健康聚合

**文件**

- 新建：`Sources/MCP/GatewayProcessSupervisor.swift`、`Tests/UtilityTests/GatewayProcessSupervisorTests.swift`
- 修改：`Sources/MCP/PythonDaemon.swift`、`Sources/MCP/MCPProcessManager.swift`、`Sources/Core/Constants.swift`、`Sources/MCP/PythonScriptRunner.swift`（如需环境变量注入，按双注入点规则同步）、`Sources/Gateway/` 生成常量与副本、`Tests/UtilityTests/GatewayDomainContractTests.swift`
- 文档：`.claude/docs/architecture/python-runtime.md`、`.claude/docs/architecture/contracts.md`

**接口**

- 产出：`PythonDaemon` 健康端点抽象（HTTP/UDS）、角色配置（entry、socket/port、ready signal、service、stop timeout、环境闭包）；`GatewayProcessSupervisor` 启动顺序 memory-worker → scheduler-worker → gateway-edge，单角色崩溃独立重启，聚合状态，`stopAndWait()` 汇总所有子进程。
- 产出：`MCPProcessManager` 通过 supervisor 暴露聚合 State/EventBus；`GatewayEntry.gatewayEdge/memoryWorker/schedulerWorker`；不保留旧单一 server daemon 路径。

**验收**

- [ ] 默认租户本地启动三角色并健康就绪；单角色崩溃/卡死按上限重启，其他角色不受影响；退出时所有子进程/Socket/端口释放，无孤儿
- [ ] 角色启动顺序、端口/租约/环境变量（含双注入点）正确；旧 `GatewayEntry.server` 引用清零
- [ ] Swift 单测覆盖健康成功/失败、UDS 端点、崩溃重启、超时停止、聚合状态与 EventBus 通知

**验证**

- 命令：`swift build`；`swift test --filter GatewayProcessSupervisorTests`；`swift test --filter GatewayDomainContractTests`；`bash scripts/run-tests.sh`；`python3 scripts/gen-contracts.py --check`
- 期望：构建通过；定向与全量测试通过

**依赖 / 规模**：C5,C6 / M

- [ ] 步骤 1：写 supervisor/健康/退出清理单测并确认失败
- [ ] 步骤 2：实现角色配置、健康端点与 supervisor，迁移 MCPProcessManager
- [ ] 步骤 3：运行 Swift 构建、定向与全量测试、契约检查

## D1 `sync_store`/`scheduler_state` 与数据契约同步

**文件**

- 新建：`src/agent_gateway/services/memory/sync_store.py`、`src/agent_gateway/services/scheduler/leases.py`（可复用 C4 基础后完善）
- 修改：`src/agent_gateway/core/storage.py`、`contracts/data.json`、`utility/Sources/Gateway/data.json`、`utility/Sources/Core/ArchiveScope.swift`、`utility/scripts/check-data-contract.py`（仅必要映射）
- 测试：`tests/test_memory_sync_store.py`（新建）、`tests/test_data_contract.py`

**接口**

- 产出：`SyncStore(context, path)` 表 `memory_projection_outbox`、`memory_projection_tombstones`、`memory_projection_scans`、`memory_projection_scan_seen`、`memory_projection_orphans`、`memory_projection_state`；方法 `enqueue_intent(layer, source_id, operation, generation, payload_digest)`、`claim(limit, lease_s)`、`fail(job_id, error, backoff)`、`ack(job_id)`、`record_tombstone(...)`、`confirm_tombstone(...)`、`list_tombstones()`、`queue_stats()`；WAL、busy_timeout 5 s、租约 60 s、退避 5 s→3600 s、20 次 quarantine。
- 产出：`scheduler_state.sqlite` 租约/job 状态 schema；数据文件进入 `DATA_FILES`、`contracts/data.json` 与 utility `ArchiveScope`；文件路径由 `TenantContext.root` 决定，默认租户兼容旧路径。

**验收**

- [ ] 首次创建空库；损坏文件移入废纸篓并重建；租约过期重领、退避、quarantine 不丢任务、并发领取无重复
- [ ] 两租户库/行作用域隔离；数据契约双仓导出校验一致
- [ ] `memory_sync.sqlite` 与 `scheduler_state.sqlite` 打开参数（WAL/busy_timeout）测试通过

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_memory_sync_store tests.test_data_contract -v`；gateway `--export-contracts`/`--check-contracts`；utility `python3 scripts/check-data-contract.py`
- 期望：PASS/ok

**依赖 / 规模**：C3 / M

- [ ] 步骤 1：写队列/退避/损坏/双租户/契约失败测试
- [ ] 步骤 2：实现 store 与契约同步
- [ ] 步骤 3：运行定向测试与双仓契约检查

## D2 投影映射、事务与 `link.py` 去吞异常

**文件**

- 新建：`src/agent_gateway/services/memory/projection.py`
- 修改：`src/agent_gateway/services/memory/link.py`、`src/agent_gateway/services/memory/store.py`
- 测试：`tests/test_memory_graph.py`、`tests/test_memory_projection.py`（新建）

**接口**

- 产出：`project_payload(context, layer, payload) -> ProjectedRecord` 纯映射；`apply_projection(connection, context, record) -> bool` 单事务写节点+owned 边+metadata（`projection_digest`/`projected_at`/`projection_generation`/tenant/user 作用域）；`project_one(...)` 入口。
- 行为：`link.py` 投影入口显式抛错或返回失败结果，不再内部扣留异常；只更新投影拥有的边，不删除语义事实边；metadata 合并保留未知语义键。

**验收**

- [ ] 节点成功边失败/边成功节点失败在单事务内回滚，无半投影；故障注入测试通过
- [ ] 重复投影幂等，旧 generation/乱序不覆盖新状态；不同租户同 source_id 不碰撞
- [ ] 旧 v10 图库与新 metadata 共存，语义元数据不丢失

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_memory_projection tests.test_memory_graph -v`
- 期望：PASS

**依赖 / 规模**：D1 / M

- [ ] 步骤 1：写事务失败/幂等/乱序/边归属测试并确认失败
- [ ] 步骤 2：实现纯映射、事务应用并改造 link.py
- [ ] 步骤 3：运行定向测试与 mypy

## D3 outbox-first 写路径与物理删除 tombstone

**文件**

- 修改：`src/agent_gateway/services/memory/{hot,archive,lifecycle,consolidate,store,projection}.py`、`src/agent_gateway/services/memory/service.py`
- 测试：`tests/test_memory_write.py`、`tests/test_memory_archive_relocate.py`、`tests/test_memory_lifecycle.py`、`tests/test_memory_consolidate.py`

**接口**

- 产出：所有写入口先 `SyncStore.enqueue_intent(context, layer, source_id, operation, generation, payload_digest)` 持久化意图，再执行 Qdrant 主写入/状态变更；意图失败时拒绝主变更并返回可见错误（删除类 fail closed）。
- 产出：物理 purge 前 `record_tombstone` 持久化；主对象删除后标记待确认，worker 依据 tombstone 与 primary 状态删除图节点；热层/冷层/归档/恢复/整理写后立即尝试投影但不阻塞响应。

**验收**

- [ ] 热层新建/去重/状态/supersede/归档恢复、冷层 upsert/forget、consolidate 摘要均有 outbox 意图；无吞异常静默分叉
- [ ] Qdrant 写失败/意图失败/投影失败各路径语义符合 outbox-first；物理删除前 tombstone 已落盘，队列不可写时拒绝删除
- [ ] 正常路径响应/行为与现有测试一致，双租户写入各自队列与图投影

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_memory_write tests.test_memory_archive_relocate tests.test_memory_lifecycle tests.test_memory_consolidate -v`
- 期望：PASS

**依赖 / 规模**：D2 / M

- [ ] 步骤 1：为每个写入口写意图/主写/投影失败测试并确认失败
- [ ] 步骤 2：接入 enqueue_intent、tombstone 与立即尝试投影
- [ ] 步骤 3：运行记忆写路径定向测试与 mypy

## D4 memory-worker 消费/全量扫描/调度与 CLI

**文件**

- 修改：`src/agent_gateway/services/memory/projection.py`、`src/agent_gateway/services/memory/worker.py`、`src/agent_gateway/services/scheduler/jobs.py`、`src/agent_gateway/services/scheduler/worker.py`
- 新建：`scripts/reconcile_memory_projection.py`
- 测试：`tests/test_memory_projection.py`、`tests/test_scheduler_worker.py`、`tests/test_reconcile_cli.py`（新建）

**接口**

- 产出：worker 消费循环 `drain_queue(context, limit=100)`；全量扫描 `scan_primary(context, scan_id=None, page_size=256, cursor=None)`；`reconcile_once(context)`；scheduler job 注册 drain/scan/reconcile；CLI 参数 `--tenant-id`（默认本地租户）、`--dry-run`、`--apply`、`--scan`、`--limit`、`--cursor`、`--requeue-quarantine`，输出 `truncated`/`remaining`/`next_cursor`/`scan_id`/`status`。
- 行为：只有完成 scan 且两轮确认/单点复核才判 orphan；无 tombstone 的 orphan 只隔离告警，不自动删除；scan 状态持久化 cursor。

**验收**

- [ ] 队列每轮 100、租约 60 s、退避/quarantine 按预算执行，1000 条积压多轮清空且 `remaining=0`
- [ ] 扫描中断可续跑；完成后按双轮/复核判定 orphan；CLI dry-run 不修改数据；两租户不跨库
- [ ] scheduler-worker 触发任务按租约执行，stop 2 s 内取消；状态字段可观测

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_memory_projection tests.test_scheduler_worker tests.test_reconcile_cli -v`；`PYTHONPATH=src .venv/bin/python scripts/reconcile_memory_projection.py --help`
- 期望：PASS；help 正常

**依赖 / 规模**：D3,C4 / M

- [ ] 步骤 1：写分页/续跑/orphan/退避/CLI 输出测试并确认失败
- [ ] 步骤 2：实现 worker 消费、扫描、调度注册与 CLI
- [ ] 步骤 3：运行定向测试与 CLI 冒烟

## D5 双写故障注入/崩溃/竞态/双租户测试

**文件**

- 新建：`tests/test_memory_projection_recovery.py`
- 修改：`tests/test_memory_sync_store.py`、`tests/test_memory_write.py`、`tests/test_memory_episode.py`

**接口**

- 覆盖 D1-D4 公开接口与 D3 所有写入口；monkeypatch 图事务、Qdrant 写入、IPC/锁失败、进程 kill 注入点。

**验收**

- [ ] 覆盖 primary 成功/节点失败/边失败、Qdrant 失败、archive/restore 半失败、consolidate 半失败、purge tombstone 窗口、崩溃各阶段、重复/乱序/并发领取、扫描中断/完整判定
- [ ] 每场景最终收敛、幂等无重复副作用、无任务丢失或 quarantine 可见；双租户隔离不串数据/队列
- [ ] 旧库 v10、新 metadata、损坏/重建 SQLite 测试通过

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_memory_projection_recovery tests.test_memory_projection tests.test_memory_sync_store tests.test_memory_write tests.test_memory_episode -v`
- 期望：PASS

**依赖 / 规模**：D4 / M

- [ ] 步骤 1：逐类写故障注入测试并确认失败
- [ ] 步骤 2：修复暴露的投影/扫描/入队缺陷
- [ ] 步骤 3：运行定向回归与 mypy

## E1 `WorkspaceState` 与 `TerminalBackendProtocol`

**文件**

- 新建：`Sources/Workspace/WorkspaceState.swift`
- 修改：`Sources/Terminal/TerminalBackend.swift`、`Sources/Terminal/TmuxNotificationTap.swift`
- 测试：`Tests/UtilityTests/WorkspaceProtocolTests.swift`、`WorkspaceStateTests.swift`（新建）

**接口**

- 产出：`WorkspaceSessionSummary`、`WorkspaceState`、`WorkspaceStateObserving` 从 `WorkspaceManager.swift` 迁出；`TerminalBackendProtocol`（`prepare/launch/kill/liveIDs/currentPaths/foregroundCommands/sendCommand/notificationLogPath/startNotificationTap/stopNotificationTap`）；`TmuxNotificationTap(backend:)` 注入。

**验收**

- [ ] 类型与现有 `WorkspaceWindowController`/`WorkspaceSnapshot`/`SubTerminalPane` 引用兼容并编译
- [ ] `TmuxNotificationTap` 不再强制创建 `TmuxBackend()`，可用 fake 注入
- [ ] 现有 workspace 协议测试通过

**验证**

- 命令：`swift build`；`swift test --filter WorkspaceProtocolTests`
- 期望：Build complete；tests passed

**依赖 / 规模**：C7 / S

- [ ] 步骤 1：移动 DTO/观察协议并编译
- [ ] 步骤 2：新增协议与注入构造，运行现有测试

## E2 `WorkspaceDocumentController` 抽取

**文件**

- 新建：`Sources/Workspace/WorkspaceDocumentController.swift`
- 修改：`Sources/Workspace/WorkspaceManager.swift`（逐步委托，E5 删除）
- 测试：`Tests/UtilityTests/WorkspaceDocumentControllerTests.swift`（新建）

**接口**

- 产出：`WorkspaceDocumentController` 持有 `document`/`storedByID`、`WorkspaceStore`/`TerminalSessionStore`；方法 `loadIfNeeded()`、`persist(mountedSessions:)`、`apply(restorePlan:)`、CRUD/selection、`entry/cwd/title/createdAt/sessionIDs/updateStoredTitle/removeReference`、`reloadProtocols()`。

**验收**

- [ ] 临时目录测试覆盖首次加载/迁移/重归因/恢复计划/损坏隔离/未恢复 session 保留
- [ ] `WorkspaceStore` 并发协议合并与 `WorkspaceProtocolTests` 语义不变
- [ ] controller 无 UI/AppKit 依赖

**验证**

- 命令：`swift build`；`swift test --filter WorkspaceDocumentControllerTests`；`swift test --filter WorkspaceProtocolTests`
- 期望：通过

**依赖 / 规模**：E1 / M

- [ ] 步骤 1：写 controller 临时目录测试并确认失败
- [ ] 步骤 2：抽取加载/持久化/恢复方法并在 Manager 委托
- [ ] 步骤 3：运行定向与现有测试

## E3 `WorkspaceSessionRuntime` 与通知组件

**文件**

- 新建：`Sources/Workspace/WorkspaceSessionRuntime.swift`、`Sources/Workspace/WorkspaceNotificationPresenter.swift`
- 修改：`Sources/Workspace/WorkspaceManager.swift`（逐步委托）
- 测试：`Tests/UtilityTests/WorkspaceSessionRuntimeTests.swift`、`WorkspaceNotificationPresenterTests.swift`（新建）

**接口**

- 产出：`WorkspaceSessionRuntime` 持有 `mountedSessions`/backend/tap/viewSize；方法 `mountSelectedWorkspace(...)`、`ensureMainSession(initialCommand:)`、`ensureSubSession(...)`、`startSession(...)`、`detachMountedSessions(keepNotificationTap:)`、`detachMountedSubSessions()`、`refreshWorkingDirectories()`、`wire(...)`、`sendCommand(_:to:)`、`liveIDs()`、`foregroundCommands()`；`pendingStartCommand` 改为显式 `initialCommand` 参数。
- 产出：`WorkspaceNotificationPresenter` 负责 3 s 同 id 去重、聚焦抑制与通知发布。

**验收**

- [ ] fake backend 测试启动顺序（stop tap→prepare→launch）、退出清理、分离保留/停止 tap、目录刷新
- [ ] 通知 3 s 去重与聚焦抑制测试通过
- [ ] `WorkspaceRestorePlan` 应用后挂载/空态语义不变

**验证**

- 命令：`swift build`；`swift test --filter WorkspaceSessionRuntimeTests`；`swift test --filter WorkspaceNotificationPresenterTests`；`swift test --filter WorkspaceProtocolTests`
- 期望：通过

**依赖 / 规模**：E2 / M

- [ ] 步骤 1：写 fake backend 测试并确认失败
- [ ] 步骤 2：抽取会话运行与通知组件，迁移 `pendingStartCommand`
- [ ] 步骤 3：运行定向与现有测试

## E4 `WorkspaceMeshService`/命令路由/协议轮询

**文件**

- 新建：`Sources/Workspace/WorkspaceMeshService.swift`、`Sources/Workspace/WorkspaceMeshCommandRouter.swift`、`Sources/Workspace/WorkspaceProtocolWatcher.swift`
- 修改：`Sources/Workspace/WorkspaceManager.swift`（逐步委托）
- 测试：`Tests/UtilityTests/WorkspaceMeshServiceTests.swift`、`WorkspaceMeshCommandRouterTests.swift`

**接口**

- 产出：`WorkspaceMeshService` 持有 mesh/inboxWatcher/retry/status/protocol 定时器；`refreshMesh()`、`syncInboxDirectories()`、`scheduleMeshRetry()`、`reloadProtocolsFromDisk()`、`stop()`。
- 产出：`WorkspaceMeshCommandRouter` 接收 `WorkspaceMeshRuntime` 协议（workspaces、session snapshot、sendCommand、startWorkspaceMainSession、protocolChanged、notify、stateChanged），负责 `handleMeshMessage`/任务队列/15 s token/control start/agent launch；`WorkspaceProtocolWatcher` 2 s 轮询 `WorkspaceStore.load()` 变更通知。

**验收**

- [ ] 既有 `WorkspaceMeshTests` 全绿；fake runtime 覆盖 control start 一次性命令、task/reply 排队、移除 deregister、协议变更刷新
- [ ] 2 s/30 s/15 s/15 次上限与 `meshRetryLimit=30` 语义不变
- [ ] `mcpStateChanged` 非 running 清理 inbox 与停止 watcher 行为不变

**验证**

- 命令：`swift build`；`swift test --filter WorkspaceMeshTests`；`swift test --filter WorkspaceMeshServiceTests`；`swift test --filter WorkspaceMeshCommandRouterTests`
- 期望：通过

**依赖 / 规模**：E3 / M

- [ ] 步骤 1：写 fake runtime/service 测试并确认失败
- [ ] 步骤 2：抽取 mesh 服务/命令路由/协议轮询
- [ ] 步骤 3：运行全部 Mesh 测试

## E5 `WorkspaceWindowRouter`/Coordinator 与删除旧类

**文件**

- 新建：`Sources/Workspace/WorkspaceWindowRouter.swift`、`Sources/Workspace/WorkspaceCoordinator.swift`
- 修改：`Sources/App/AppDelegate.swift`、`Sources/App/UI/MenuBarManager.swift`、`Sources/Workspace/WorkspaceWindowController.swift`
- 删除：`Sources/Workspace/WorkspaceManager.swift`
- 测试：全量 Workspace 测试

**接口**

- 产出：`WorkspaceCoordinator`（`@MainActor final class`）持有 DocumentController/SessionRuntime/NotificationPresenter/WindowRouter/MeshService/MeshCommandRouter/ProtocolWatcher；对外 `static let shared`、`showWindow()`、`toggleWindow()`、`shutdown()`、`state`、`observer`。
- 消费：E1-E4 接口；`AppDelegate` 5 处调用与 `MenuBarManager`/`WorkspaceWindowController` 改 `WorkspaceCoordinator.shared`。

**验收**

- [ ] 全仓无 `WorkspaceManager` 符号、别名、转发 extension；Swift 编译通过
- [ ] 外部调用点与状态 reload 行为一致，`showWindow/toggleWindow/shutdown` 生命周期顺序保持
- [ ] backend 不可用时 `didRestore=false`；`persist` 保留未恢复 session

**验证**

- 命令：`swift build`；`swift test`；`python3 scripts/check-architecture.py`
- 期望：Build complete；全部测试通过

**依赖 / 规模**：E4 / M

- [ ] 步骤 1：实现 WindowRouter 与 Coordinator 装配
- [ ] 步骤 2：更新调用方，删除 `WorkspaceManager.swift`
- [ ] 步骤 3：全量构建与测试通过，确认无旧符号引用

## E6 Workspace 测试、CLI 回归与文档同步

**文件**

- 测试：`Tests/UtilityTests/WorkspaceDocumentControllerTests.swift`、`WorkspaceSessionRuntimeTests.swift`、`WorkspaceNotificationPresenterTests.swift`、`WorkspaceMeshCommandRouterTests.swift`
- 文档：`.claude/docs/architecture/workspace.md`、`.claude/docs/architecture/agent-mesh.md`
- 验证入口：`Sources/CLI/WorkspaceCheckCommand.swift`、`Sources/CLI/WorkspaceCommand.swift`（只做回归）

**接口**

- 保持 `workspace-check --state/--sessions/--roundtrip/--reattach/--restore --live` 输出字段与 `workspace enable/disable` 行为。

**验收**

- [ ] 新组件测试覆盖恢复失败重试、未恢复持久化、挂载/分离顺序、通知聚焦抑制、control start 并发防重、协议变更刷新
- [ ] `swift run utility workspace-check --state`、`--roundtrip`、`--restore --live` 输出与迁移前一致；`workspace enable/disable` 并发测试通过
- [ ] 架构文档组件表与 `agent-mesh.md` 入口名更新，无旧 Manager 描述

**验证**

- 命令：`bash scripts/run-tests.sh`；`python3 scripts/check-doc-contracts.py`
- 期望：全部通过

**依赖 / 规模**：E5 / M

- [ ] 步骤 1：补齐组件测试与 CLI 回归检查
- [ ] 步骤 2：更新两篇架构文档
- [ ] 步骤 3：运行 `run-tests.sh` 与文档契约检查

## F1 聚合状态/指标端点与 `runtime status` CLI

**文件**

- 新建：`src/agent_gateway/cli/runtime_status.py`、`src/agent_gateway/services/edge/status.py`、`src/agent_gateway/services/runtime/metrics.py`
- 修改：`src/agent_gateway/services/edge/{server,routes}.py`、`src/agent_gateway/services/memory/worker.py`、`src/agent_gateway/services/scheduler/worker.py`、`contracts/observability.json`、`contracts/api.json`（如新增路径需登记）
- 测试：`tests/test_runtime_status.py`、`tests/test_metrics.py`、`tests/test_observability_contract.py`、`tests/test_api_contract.py`

**接口**

- 产出：edge `GET /api/runtime/status`（按请求租户、需现有回环/Bearer 规则）返回角色/组件、PID/状态/ready/heartbeat/uptime、IPC 请求/失败/延迟、outbox 统计、scan 状态、调度任务状态聚合；`GET /metrics` 返回低基数 Prometheus 文本；`GET /health` additive `components`/`ready`。
- 产出：CLI `agent-gateway runtime status --json [--tenant-id]` 与 `runtime health`；状态聚合 1 s 查询超时，失败返回 `status_partial`；不暴露记忆正文/查询/凭据。

**验收**

- [ ] 状态端点/CLI 可观察各角色就绪、IPC 错误、队列积压/quarantine、扫描进度、调度租约与最近错误；慢/挂起角色在 1 s 内返回 partial
- [ ] `/metrics` 无 `tenant_id`/`user_id`/query/内容等高基数标签；`/health` 保持旧字段兼容
- [ ] API/观测契约/权限测试通过

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_runtime_status tests.test_metrics tests.test_observability_contract tests.test_api_contract -v`
- 期望：PASS

**依赖 / 规模**：D5,C7 / M

- [ ] 步骤 1：写状态聚合/超时/脱敏/指标基数测试并确认失败
- [ ] 步骤 2：实现 status/metrics/CLI 与角色上报
- [ ] 步骤 3：运行定向测试与契约检查

## F2 可观测性验收、故障演练与运维文档

**文件**

- 新建：`agent-gateway/docs/operations.md`、`scripts/observability_drill.py`
- 修改：`agent-gateway/docs/contracts.md`、`agent-gateway/README.md`、`agent-gateway/README.zh.md`、`agent-gateway/CLAUDE.md`、`utility/.claude/docs/architecture/python-runtime.md`
- 测试：`tests/test_observability_drill.py`（新建）

**接口**

- 产出：故障演练脚本在隔离环境运行：worker 崩溃/卡死/重启、IPC 超时/断连、outbox 积压/quarantine、SQLite 锁冲突、租约接管、状态 partial、日志脱敏；输出可附加到 Review/验收记录。
- 产出：运维文档覆盖角色拓扑、端口/socket、启动顺序、健康判断、日志/状态/指标字段、故障处理、多租户部署与共享 Qdrant、备份/回滚。

**验收**

- [ ] 演练全部通过，日志/状态输出满足事件字典且无敏感内容
- [ ] 运维文档与契约/实际接口字段一致，回滚步骤可执行
- [ ] 演练脚本退出清理临时环境且不访问生产数据/凭据

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python scripts/observability_drill.py`；`PYTHONPATH=src .venv/bin/python -m unittest tests.test_observability_drill -v`；`python3 scripts/check-doc-contracts.py`
- 期望：全部 PASS

**依赖 / 规模**：F1,E6 / M

- [ ] 步骤 1：实现隔离环境演练脚本与断言
- [ ] 步骤 2：编写运维文档并同步受管文档
- [ ] 步骤 3：运行演练、测试与文档契约检查

## G1 独立 Review 1（架构/租户/契约/安全）与修复

**文件**

- 新建：`reviews/review-1.md`、`reviews/review-1-fixes.md`
- 修改：按 Review 发现修复的源码/测试/文档

**接口**

- 独立审查范围：角色边界、依赖方向、`TenantContext` 与租户隔离、默认租户兼容、入口/运行态/数据/API/工具/观测契约、迁移/降级、隐私与日志脱敏、无旧路径/开关/shim。

**验收**

- [ ] 独立审查者完成全量 diff/关键路径阅读并输出阻断/应修/建议分级报告
- [ ] 所有阻断/应修项有对应修复与回归测试，复核关闭；建议项记录处置
- [ ] 修复不引入新兼容层、配置键或未同步契约

**验证**

- 命令：按发现项运行定向测试 + `ruff`/`mypy`/`swift test`；`git diff --check`
- 期望：测试通过，修复记录完整

**依赖 / 规模**：F2 / M

- [ ] 步骤 1：委托独立审查者只读审查并落盘 `review-1.md`
- [ ] 步骤 2：逐项修复并补回归测试
- [ ] 步骤 3：复核关闭并记录 `review-1-fixes.md`

## G2 独立 Review 2（一致性/故障/观测/性能）与修复

**文件**

- 新建：`reviews/review-2.md`、`reviews/review-2-fixes.md`
- 修改：按 Review 发现修复的源码/测试/文档

**接口**

- 独立审查范围：outbox-first 协议与崩溃窗口、投影事务/边归属/扫描 orphan、SQLite 锁与租约、IPC 背压/超时/取消、进程监督与退出、可观测性完整性/基数/脱敏、预算执行、性能与回滚可执行性。

**验收**

- [ ] 独立审查者完成故障路径/并发/可观测性与性能预算审查并输出分级报告
- [ ] 所有阻断/应修项修复、回归测试通过并复核关闭
- [ ] Review 2 覆盖 Review 1 修复后代码状态，无新增回退

**验证**

- 命令：按发现项运行定向/故障/压力测试、`ruff`、`mypy`、`swift test`；`git diff --check`
- 期望：测试通过，修复记录完整

**依赖 / 规模**：G1 / M

- [ ] 步骤 1：独立审查并落盘 `review-2.md`
- [ ] 步骤 2：逐项修复与回归测试
- [ ] 步骤 3：复核关闭并记录 `review-2-fixes.md`

## G3 隔离端到端验证（双租户/故障/宿主/Workspace）

**文件**

- 修改：`scripts/e2e_roles.py`、`scripts/observability_drill.py`（如需要）
- 新建：`reviews/e2e-report.md`、`reviews/e2e-logs/`（隔离输出摘要）

**接口**

- 产出：临时 `HOME`/`GATEWAY_HOME`/缓存/图库/Qdrant/SQLite，合成记忆与本地 mock LLM；运行真实角色进程（edge/memory-worker/scheduler-worker/token-proxy）与 Swift 宿主测试/CLI。
- 场景：默认租户全链路 remember/recall/archive/forget/purge、重启恢复；双租户隔离与双 worker 路由；worker 崩溃/卡死/重启与 IPC 重连；outbox 崩溃窗口/积压/扫描续跑/CLI；MCP/REST/Mesh/quality/token-proxy；Workspace 组件测试、`workspace-check`、`workspace enable/disable`；停止无残留。

**验收**

- [ ] 全部场景通过；双租户无数据/队列/配置/缓存串用；故障后收敛且状态/日志断言通过
- [ ] 隔离环境不触碰生产配置/凭据/数据；退出后临时进程与端口/socket 清理
- [ ] 报告记录命令、关键输出、剩余风险与 L1/L2/L3 证据等级

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python scripts/e2e_roles.py --all`；`swift run utility workspace-check --state --roundtrip`；`bash scripts/e2e-settings.sh`（隔离 HOME）
- 期望：全部退出码 0；报告落盘

**依赖 / 规模**：G2 / M

- [ ] 步骤 1：完善隔离 E2E 场景与断言
- [ ] 步骤 2：运行全场景并收集日志/状态证据
- [ ] 步骤 3：修复并复跑至全绿，写 `e2e-report.md`

## G4 全量门禁、契约文档同步与状态记录

**文件**

- 文档：`agent-gateway/README.md`、`README.zh.md`、`CLAUDE.md`、`docs/architecture.md`、`docs/contracts.md`、`docs/operations.md`；`utility/.claude/docs/architecture/{contracts,python-runtime,workspace,agent-mesh}.md`、`.claude/CLAUDE.md`/`AGENTS.md`（若受管文档/配置说明受影响）
- 契约/生成物：`contracts/*.json`、`utility/Sources/Gateway/*.json` 与生成 Swift 常量
- 状态：`.agent/status.md`（两仓实际状态与待验项）

**接口**

- 消费 A1-G3 全部产出；不新增配置键/开关/兼容层。

**验收**

- [ ] gateway：`ruff format --check src tests scripts`、`ruff check src tests scripts`、`.venv/bin/mypy`、`unittest discover`、`--check-contracts`、`--check-config-schema`、`check_overfitting.py` 通过
- [ ] utility：`swift build`、`bash scripts/run-tests.sh`、`bash scripts/e2e-settings.sh`、`gen-contracts.py --check`、`check-contracts.py`、`check-doc-contracts.py`、`check-data-contract.py` 通过
- [ ] 两仓文档/契约/状态一致，Review 与 E2E 报告齐全；提交推送仅用户明确授权后执行

**验证**

- 命令：按全局约束列出的双仓全量命令；`git status`/`git diff --check`；`python3 scripts/check-overfitting.py`
- 期望：全部退出码 0；工作区只包含本次计划相关改动

**依赖 / 规模**：G3 / M

- [ ] 步骤 1：运行两仓全量门禁并修复失败
- [ ] 步骤 2：同步 README/CLAUDE/架构/契约生成物与状态记录
- [ ] 步骤 3：整理证据与待用户批准提交清单

## 检查点 A（A1-A4）

- [ ] 角色/入口/运行态/数据/可观测性契约锁定；AST 与脱敏守卫、隔离夹具基线通过
- [ ] 契约导出/生成物双仓一致，旧入口不再作为后续实现路径

## 检查点 B（B1-B5）

- [ ] 配置导入无副作用；双租户布局/调参/用户/notes/proxy/quality/usage 隔离通过
- [ ] 静态守卫与配置 schema、mypy、ruff、定向测试通过

## 检查点 C（C1-C7）

- [ ] 三角色 + token-proxy 独立启动/停止/崩溃恢复；主机监督无孤儿；IPC/租约/健康聚合通过
- [ ] 默认租户外部行为回归、双租户路由隔离、架构守卫通过

## 检查点 D（D1-D5）

- [ ] outbox-first 意图/投影/扫描/退避/quarantine/CLI 按预算收敛；双租户与数据契约通过
- [ ] 崩溃/乱序/锁冲突/半投影/tombstone 窗口测试全部通过

## 检查点 E（E1-E6）

- [ ] `WorkspaceManager.swift` 删除且无 shim；组件单测、既有测试、CLI 与文档契约通过

## 检查点 F（F1-G4）

- [ ] 状态/指标/日志/CLI 观测验收与故障演练通过
- [ ] 两轮独立 Review 关闭、隔离 E2E 通过、双仓全量门禁与契约文档同步完成
