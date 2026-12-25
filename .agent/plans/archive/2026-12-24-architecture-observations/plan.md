# 四项架构观察项与多租户角色化架构总纲计划

**目标：** 一次性关闭 2026-12-19 架构复审遗留的四项观察项，并把 agent-gateway 收敛为可多租户扩展的角色进程架构：租户内核、角色进程、outbox-first 一致性、配置运行期化、`WorkspaceManager` 拆分，补齐可观测性、两轮独立 Review 与隔离端到端验证。

**背景：** 上一轮只修复同批高优先级项及 `WorkspaceStore`、`QDRANT_PATH` 等子问题；四项主体仍在当前代码中，且用户已明确后续要支持单人和多企业多租户多用户，单用户/单机/单进程不能作为架构前提。

**架构：** `TenantContext(tenant_id, user_id, root)` 贯穿所有边界；gateway 拆为 `gateway-edge`、`memory-worker`、`scheduler-worker` 与独立 `token-proxy`，通过内部 IPC 传递租户上下文与请求追踪；`memory-worker` 独占租户 Qdrant/图库/同步队列，Qdrant 为唯一事实源，`memory_graph.sqlite` 为 outbox-first 驱动的幂等派生索引；配置去掉所有导入期快照；utility 侧删除 `WorkspaceManager`，拆为 Coordinator 与单一职责组件。

**技术栈：** Python 3.12（unittest / mypy strict / ruff / aiohttp）；Swift / AppKit / SwiftPM；GRDB 本地 SQLite；Qdrant 本地嵌入与服务端模式；Unix Domain Socket 内部 IPC。

**计划状态：** 已取代（由 2026-12-25-gateway-multitenant 取代）

**依据：** 2026-12-19 架构复审记录；2026-12-24 多租户能力修正（用户原话：后续要扩展支持单人和多企业多租户多用户）；2026-12-24 总纲重写要求（一次做齐、每阶段完整计划、至少两次 Review、隔离端到端验证、可观测性、quality/token_proxy 有必要就做）；两仓现有代码与契约只读核对。

## 非目标

- 不实现完整 SaaS 租户管理产品面（管理员后台、计费、配额套餐、跨租户运营 UI）；但交付可运行的租户解析扩展点、租户配置根、隔离存储/队列/调度/进程拓扑与双租户验证（依据：用户 2026-12-24 修正只要求后续扩展支持，未要求本次做管理平台）。
- 不新增用户级配置键、灰度开关或兼容回退开关（依据：项目规则「架构升级一次到位、不保留开关或配置项」）。
- 不保留 `WorkspaceManager` 或旧单进程 `server` 入口的类型别名、转发扩展、兼容 shim（依据：项目规则「不降级、不保留旧架构旧逻辑」）。
- 不改变 MCP 工具名称与输入 schema、REST 既有路径与语义、`/mesh/*` 行为、提示词内容；仅允许新增可观测性字段/端点并同步契约（依据：跨仓契约与测试锁定）。
- 不改变 `workspaces.json`、`terminal-sessions.json` 的持久化格式与 `workspace-check` 输出（依据：`WorkspaceProtocolTests`、`WorkspaceCheckCommand`）。
- `quality` 与 `token_proxy` 不做功能重设计或评分/路由规则改造；只做角色/租户边界、配置去快照、usage 存储租户作用域、可观测性与必要的数据迁移（依据：用户「有必要性就做」）。

## 全局约束

- 路径：gateway 改动位于 `agent-gateway` 仓（`src/agent_gateway/`、`tests/`、`scripts/`、`contracts/`、`README*.md`、`CLAUDE.md`、`docs/contracts.md`）；宿主改动位于 `utility` 仓（`Sources/`、`Tests/`、`.claude/docs/architecture/`）。
- 依赖方向：`core/ ← services/*`；`core` 不 import `services`；`services/edge` 不 import 领域存储实现；`services/memory`、`services/scheduler`、`services/proxy` 不 import `services.mcp`（AST 测试守卫）。
- 类型边界：跨语言/未知键树统一 `ConfigValue` 或 `JsonValue`；禁止新增 `[String: Any]`、`as? [String: Any]`、`JSONSerialization`；mypy strict 覆盖 `src`/`tests`/`scripts`。
- 多租户边界：`StorageLayout`、`MemoryRuntime`、`SchedulerRuntime`、`memory_sync.sqlite`、`scheduler_state.sqlite`、mesh 注册表/路由状态、prompt 缓存、proxy/quality 配置、usage 存储均按 `TenantContext` 作用域或显式注入；禁止模块级默认租户、默认用户、全局数据路径常量；本地默认租户复用现有 `GATEWAY_HOME`/`GATEWAY_USER_ID`，跨租户不得共享 collection、SQLite、缓存或锁。
- 进程边界：`gateway-edge` 只做协议/鉴权/租户解析/路由，不持有 Qdrant、图库、同步队列、调度状态；`memory-worker` 独占租户记忆存储与投影 worker；`scheduler-worker` 只经 IPC 触发任务；`token-proxy` 保持独立入口。
- 配置唯一来源：生产代码只经 `core.config`/租户配置源解析；优先级保持 env → 租户 YAML → 默认值；新增访问器必须在 `config_schema` 可扫描范围；`core` 模块导入不得读取配置或创建客户端。
- 契约单一来源：`contracts/*.json` 由 gateway 导出；utility `Sources/Gateway/*.json` 逐字节同步；Swift 常量由生成器产出；`contracts/entries.json`、`contracts/runtime/*.json`、`contracts/observability.json` 与宿主生成常量同批更新。
- 持久化：删除文件/数据优先移入废纸篓；迁移前 `VACUUM INTO` 或文件备份；历史快照/归档兼容规则不变；新增数据文件进入 `DATA_FILES`、`contracts/data.json` 与 utility `ArchiveScope`。
- 可观测性：所有角色输出结构化 JSON 日志，携带 `role`/`event`/`request_id`/`trace_id`/`tenant_id`（必要时哈希 `user_id`）/`duration_ms`/`error_code`；禁止记录记忆正文、查询正文、提示词、凭据、完整文件内容；状态/指标端点只返回运行态聚合值。
- Review：实现完成后至少两轮独立 Review（第一轮架构/租户/契约/安全，第二轮一致性/并发/故障/可观测性/性能），所有阻断与应修项修复并复核关闭；Review 报告落盘到本计划目录 `reviews/`。
- 端到端验证：只使用隔离环境（临时 `HOME`、`GATEWAY_HOME`、`XDG_CONFIG_HOME`、临时 Qdrant/图库/SQLite，合成记忆与本地 mock LLM），禁止触碰生产配置、凭据与数据。
- 验证：gateway `ruff format --check src tests scripts`、`ruff check src tests scripts`、`.venv/bin/mypy`、`PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t .`、`--check-contracts`、`--check-config-schema`、`scripts/check_overfitting.py`；utility `swift build`、`bash scripts/run-tests.sh`、`bash scripts/e2e-settings.sh`、契约生成/校验/数据契约与文档契约脚本。
- 提交/推送/部署只在用户明确授权后执行；批准前只允许修改计划文件。

## 复杂度追踪

无。

## 假设

- 假设 A：用户要求的「一次做齐」覆盖四项观察项、角色进程拆分、多租户架构边界、quality/token_proxy 必要改造、可观测性、两轮 Review 与隔离端到端验证；阶段只是实施与验证顺序，不是分次发布。
- 假设 B：本地桌面仍由 utility 作为 supervisor 启动默认租户的多个角色进程；多租户部署由外部编排启动 edge 副本、按租户/分片的 memory-worker、scheduler-worker 与 token-proxy，共享 Qdrant 服务端。单进程不再作为任何契约前提。
- 假设 C：Qdrant（热/归档/冷层）是记忆唯一事实源，`memory_graph.sqlite` 是可重建派生索引；不假设 Qdrant 与 SQLite 可共享事务，使用 outbox-first 意图与幂等重投影收敛。
- 假设 D：多租户的最小控制面是 `TenantResolver` 扩展点与租户根目录/配置源；完整身份认证、计费、配额与管理后台不在本批，但 edge 不提供未鉴权的租户头直通，测试用静态 resolver。
- 假设 E：`workspaces.json` 与 gateway 记忆数据格式不变；Workspace 拆分只改内部对象边界；新数据文件仅有 `memory_sync.sqlite`、`scheduler_state.sqlite` 与运行态 socket/状态文件。
- 假设 F：运行期调参在下一操作/下一轮任务生效；存储布局、Qdrant 客户端与模型身份变化需显式重启对应角色或走 snapshot restore 重开流程。

## 取舍

| 决策 | 代价 | 什么证据会让我改主意 |
|---|---|---|
| 角色进程拆分而非单进程内组件化：edge/memory-worker/scheduler-worker/token-proxy 独立，本地由 utility supervisor 启动，多租户由外部编排 | 进程数与启动时间增加；需要内部 IPC、健康聚合、监督重启；utility 宿主改造面扩大 | 进程拆分导致本地启动/内存开销不可接受且无法通过轻量 worker 解决，或宿主无法稳定监督多子进程 |
| `TenantContext` 必传 + 租户根目录 + `TenantResolver` 扩展点；本地默认租户兼容现有路径 | 所有 handler/服务/脚本签名改造；双租户测试成本 | 若本次必须交付完整认证/配额/管理后台，则另立租户平台计划并扩大范围 |
| outbox-first 写意图再改 Qdrant，worker 从 primary 当前状态幂等投影 | 最终一致窗口；多一个 SQLite 与后台 worker；写入路径多一次本地持久化 | 出现可同时保证 Qdrant 与图库原子事务的存储方案，或写延迟预算被 outbox 持久化击穿 |
| 图库投影只写 owned 边，元数据 additive 键，不升 schema v11 | 元数据合并与扫描比较有额外开销；旧版本可能覆盖投影键需扫描修复 | 全量扫描在预算内无法完成，或 metadata 合并无法可靠保留语义键 |
| 启动布局冻结为不可变 `StorageLayout`，运行期调参按操作读取 | 运行中切换模型/Qdrant 需重启或显式重开 | 产品明确要求运行中无重启切换模型且可接受迁移成本 |
| `WorkspaceManager` 一次拆为 Coordinator + 组件并删除旧类 | 新增文件/协议/依赖注入样板，短期 diff 大 | 拆分导致挂载/恢复/Mesh 定时无法由自动化测试稳定守护 |
| 只对 quality/token_proxy 做架构必要改造 | 保留其既有评分/代理业务行为，可能需要二次行为优化 | 架构改造过程中发现租户隔离或配置运行期化必须改业务语义才能正确工作 |

## 交付分档

| 阶段 | 范围 | 交付标准 |
|---|---|---|
| MVP | 阶段 0-2 全部任务 | `TenantContext`、配置无导入快照、三个 gateway 角色进程、utility supervisor、内部 IPC、基础健康与日志可运行；现有主路径可用 |
| 完整版 | 阶段 0-5 全部任务 | outbox-first 投影/对账/CLI、Workspace 拆分、可观测性收口、quality/token_proxy 必要改造完成；全量单测与双仓门禁通过 |
| 验收版 | 阶段 0-6 全部任务 | 两轮独立 Review 关闭、隔离端到端验证通过、双仓契约文档同步、状态记录真实结果；无遗留增强档 |

## 存储与迁移

| 场景 | 行为 |
|---|---|
| 首次运行（无新数据文件） | 在 `TenantContext.root`（默认租户即现有 `GATEWAY_HOME`）创建 `data/memory_sync.sqlite`、`data/scheduler_state.sqlite`、`run/` 与 `runtime/` 状态文件；空 outbox，首次扫描建立投影摘要 |
| 有旧格式数据 | 旧单用户数据归入默认租户；图库 `user_version=10` 不变，首次投影写 additive metadata（`projection_digest`/`projected_at`/generation/origin）；旧 Qdrant/图库路径不变；迁移前 `VACUUM INTO` 备份并写入 `.trash` 保留旧文件 |
| 数据文件解码失败 | `memory_sync.sqlite`/`scheduler_state.sqlite` 损坏时移入 `~/.Trash/<name>.<tenant>.corrupt-<timestamp>` 并重建空库，触发该租户全量扫描/调度重建；图库损坏沿用现有 quarantine/pre-v10 备份流程 |
| 旧版本程序写回 | 旧版本忽略新 SQLite 与 metadata 投影键，可能覆盖节点 metadata；新版本扫描比较 digest 后重新入队并修复，不删除旧键 |
| 旧版本读到新数据 | 图库 schema v10 与既有字段不变，旧版本可读默认租户并忽略未知 metadata 键；旧版本不认识新角色进程与 socket，只使用旧入口时无法与 worker 通信，回滚必须整套切回旧提交并按备份恢复；`memory_sync.sqlite`/`scheduler_state.sqlite` 可移到废纸篓，不删除图库 |

## 性能与资源预算

| 项 | 上限 | 超限行为 |
|---|---|---|
| IPC 连接/请求 | 连接 2 s；普通请求 30 s；快照/扫描长请求 600 s | 超时返回 `ipc_timeout`；长请求每 5 s 发进度帧 |
| IPC 帧与并发 | 单帧 8 MB；每 worker 32 并发、每租户 4 个重任务；每租户队列 256 | 超帧拒收 `ipc_payload_too_large`；满队列返回 `overloaded` 与 `retry_after_ms` |
| outbox 队列 | 100 jobs/轮；租约 60 s；退避 5 s→3600 s；20 次转 quarantine | 本轮停止返回 `truncated`/`remaining`；过期租约重领；quarantine 保留不丢 |
| 全量扫描 | 256 points/页；600 s 调度间隔；scan 持久化 cursor | 本轮保存 cursor/scan_id 并返回 `truncated`/`next_cursor` |
| scheduler | 租约 TTL 60 s、心跳 15 s；停止超时 2 s；单租户同任务单实例 | 租约过期可被接管；重复 start 幂等；stop 超时后强制取消 |
| SQLite 锁 | `memory_sync`/`scheduler_state` busy_timeout 5 s、WAL | 记结构化错误并保留任务/租约，不阻塞主进程 |
| 配置读取 | 每操作一次局部 `MemoryTuning`；启动一次 `StorageLayout` | 校验失败沿用现有错误，不静默回退 |
| 日志与指标 | 状态聚合查询 1 s 超时；指标仅低基数计数器/直方图桶 | 超时返回 `status_partial` 与未就绪角色；无高基数标签 |

| 项 | 超限后续跑与完整性 | 验收基线 |
|---|---|---|
| IPC 连接/请求 | 客户端可凭 `request_id` 取消；长操作保留游标/分片可续跑 | 慢请求 30 s 内返回可观测错误；长操作可续跑 |
| IPC 帧与并发 | 客户端退避重试；长操作分片/流式传输 | 超载无无界内存增长；客户端可重试成功 |
| outbox 队列 | 下轮继续；`--requeue-quarantine` 或人工重排；计数可见 | 1000 条积压多轮清空；崩溃后 60 s 内可继续 |
| 全量扫描 | 从 cursor 续跑；完成后才允许 orphan 两轮判定 | 中断重启不重复已处理页；最终 complete |
| scheduler | 未完成任务保留状态，下次启动按 next_run 恢复 | 双 scheduler 实例不同时执行同一租户任务；stop 2 s 内无残留 |
| SQLite 锁 | 下轮重试；租约机制接管 | 并发 worker 测试无数据丢失 |
| 配置读取 | 下次显式构造布局/重启角色生效 | 召回/写路径无逐行 `stat`；导入无配置读取 |
| 日志与指标 | 重试或 CLI 分角色查询 | 任一 worker 卡住不让 edge 主路径阻塞超过查询超时 |

## 文件结构

| 文件 | 动作 | 职责 |
|---|---|---|
| `agent-gateway/src/agent_gateway/core/tenant.py` | 新建 | `TenantContext`、`TenantResolver`、租户根与路径校验 |
| `agent-gateway/src/agent_gateway/core/settings.py` | 修改 | 纯常量 + `StorageLayout`/`MemoryTuning`/`SummarySettings`/`NotesSettings` 的 `from_config(context)` |
| `agent-gateway/src/agent_gateway/core/config.py` | 修改 | 租户上下文配置访问器与 `gateway_user_id(context)`，保持 schema 可扫描 |
| `agent-gateway/src/agent_gateway/core/embedder.py` | 修改 | 移除导入期模型/缓存/维度快照，按租户 layout 构造 |
| `agent-gateway/src/agent_gateway/core/observability.py` | 新建 | 结构化日志 schema、关联上下文、脱敏、低基数指标注册表 |
| `agent-gateway/src/agent_gateway/services/runtime/registry.py` | 新建 | 每角色/每租户运行时注册与引用计数，禁止模块级单例 |
| `agent-gateway/src/agent_gateway/services/runtime/scheduler_runtime.py` | 新建 | 按租户 `SchedulerRuntime` 启停、幂等、停时预算 |
| `agent-gateway/src/agent_gateway/services/ipc/{protocol,transport,client,server,errors}.py` | 新建 | 内部 JSON-RPC/流式 IPC、UDS/HTTP、租户信封、错误与背压 |
| `agent-gateway/src/agent_gateway/services/memory/runtime.py` | 新建 | `MemoryRuntime`：按租户持有 Qdrant 冷/热客户端、锁清理、显式 start/stop/reopen |
| `agent-gateway/src/agent_gateway/services/memory/worker.py` | 新建 | `memory-worker` 进程入口与内部服务端 |
| `agent-gateway/src/agent_gateway/services/scheduler/worker.py` | 新建 | `scheduler-worker` 进程入口、租约与任务状态 |
| `agent-gateway/src/agent_gateway/services/edge/{server,app,routes,mesh_runtime}.py` | 新建 | `gateway-edge` 协议入口、租户解析、路由与 mesh 组件 |
| `agent-gateway/src/agent_gateway/services/rest/routes.py` | 新建 | 通用 REST 路由构建器，不 import mcp |
| `agent-gateway/src/agent_gateway/services/memory/sync_store.py` | 新建 | 租户作用域 outbox/tombstone/scan/state 与租约退避 |
| `agent-gateway/src/agent_gateway/services/memory/projection.py` | 新建 | 纯投影映射、幂等事务、worker 与全量核对扫描 |
| `agent-gateway/src/agent_gateway/services/proxy/` | 修改 | proxy/quality 配置去导入快照、租户作用域与 usage DB 隔离、结构化观测 |
| `agent-gateway/src/agent_gateway/services/quality/config.py` | 修改 | `QualitySettings.from_config(context)` 与请求期配置读取 |
| `agent-gateway/src/agent_gateway/services/mcp/server_app.py` | 删除/替换 | 旧单进程装配移除，拆为 role 入口与薄装配模块 |
| `agent-gateway/src/agent_gateway/services/mcp/server.py` | 删除/替换 | 外部 MCP 入口迁至 `services/edge/server.py`，不保留旧入口模块 |
| `agent-gateway/scripts/reconcile_memory_projection.py` | 新建 | dry-run/apply/scan/requeue-quarantine 与租户参数续跑 CLI |
| `agent-gateway/src/agent_gateway/cli/runtime_status.py` | 新建 | `agent-gateway runtime status` 与角色/队列/租约状态查询 |
| `agent-gateway/contracts/{entries,runtime/*,data,observability}.json` | 修改/新建 | 角色入口、运行态、数据文件与可观测性契约 |
| `utility/Sources/Core/Constants.swift` | 修改 | `GatewayEntry` 新角色入口与环境变量名 |
| `utility/Sources/MCP/PythonDaemon.swift` | 修改 | 健康端点抽象（HTTP/UDS）、多角色配置、停止等待 |
| `utility/Sources/MCP/GatewayProcessSupervisor.swift` | 新建 | 本地默认租户多角色监督、聚合状态、崩溃重启、退出清理 |
| `utility/Sources/MCP/MCPProcessManager.swift` | 修改 | 改为聚合 supervisor 状态，不直接持有单一 server 进程 |
| `utility/Sources/Workspace/WorkspaceCoordinator.swift` | 新建 | Workspace 组合根与外部入口 |
| `utility/Sources/Workspace/WorkspaceDocumentController.swift` | 新建 | 文档加载/迁移/CRUD/持久化/恢复计划 |
| `utility/Sources/Workspace/WorkspaceSessionRuntime.swift` | 新建 | tmux 会话挂载/启停/退出/路径轮询 |
| `utility/Sources/Workspace/WorkspaceNotificationPresenter.swift` | 新建 | 通知去重/聚焦抑制/发布 |
| `utility/Sources/Workspace/WorkspaceWindowRouter.swift` | 新建 | 窗口创建/显示/切换/空态 |
| `utility/Sources/Workspace/WorkspaceMeshService.swift` | 新建 | mesh 注册/重试/协议轮询 |
| `utility/Sources/Workspace/WorkspaceMeshCommandRouter.swift` | 新建 | mesh 消息/任务队列/control start/agent 启动 |
| `utility/Sources/Workspace/WorkspaceProtocolWatcher.swift` | 新建 | 2 s 协议配置轮询组件 |
| `utility/Sources/Workspace/WorkspaceState.swift` | 新建 | `WorkspaceState`/`WorkspaceSessionSummary`/观察协议 |
| `utility/Sources/Terminal/TerminalBackend.swift` | 修改 | `TerminalBackendProtocol` 注入 |
| `utility/Sources/Workspace/WorkspaceManager.swift` | 删除 | 拆分后移除，不保留 shim |

## 依赖图

```mermaid
flowchart TD
    A1[A1 架构契约与设计落盘] --> A2[A2 入口与运行态契约]
    A1 --> A3[A3 可观测性规范]
    A2 --> A4[A4 隔离夹具与架构守卫]
    A3 --> A4
    A2 --> B1[B1 租户内核与解析]
    A4 --> B1
    B1 --> B2[B2 布局与调参类型]
    B2 --> B3[B3 记忆/检索去快照]
    B2 --> B4[B4 proxy/quality 必要改造]
    B3 --> B5[B5 运行期配置回归与隔离]
    B4 --> B5
    B5 --> C1[C1 MemoryRuntime 与领域服务 API]
    B1 --> C2[C2 内部 IPC 协议与传输]
    C1 --> C2
    C2 --> C3[C3 memory-worker]
    C2 --> C4[C4 scheduler-worker]
    C3 --> C5[C5 gateway-edge]
    C4 --> C5
    C5 --> C6[C6 server_app 移除与角色入口]
    C5 --> C7[C7 utility 多角色监督]
    C6 --> C7
    C3 --> D1[D1 sync_store 与数据契约]
    D1 --> D2[D2 投影映射与事务]
    D2 --> D3[D3 outbox-first 写路径]
    D3 --> D4[D4 worker 消费/扫描/CLI]
    D4 --> D5[D5 故障/竞态/双租户测试]
    C7 --> E1[E1 WorkspaceState 与后端协议]
    E1 --> E2[E2 DocumentController]
    E2 --> E3[E3 SessionRuntime 与通知]
    E3 --> E4[E4 Mesh 组件]
    E4 --> E5[E5 WindowRouter/Coordinator 与删除旧类]
    E5 --> E6[E6 Workspace 测试/CLI/文档]
    D5 --> F1[F1 状态/指标聚合与 CLI]
    C7 --> F1
    E6 --> F2[F2 可观测性验收与故障演练]
    F1 --> F2
    F2 --> G1[G1 Review 1 与修复]
    G1 --> G2[G2 Review 2 与修复]
    G2 --> G3[G3 隔离端到端验证]
    G3 --> G4[G4 全量门禁/契约文档/状态]
```

## 任务

任务明细见 [tasks.md](tasks.md)，索引如下：

| 编号 | 任务 | 依赖 | 规模 |
|---|---|---|---|
| A1 | 架构契约、角色边界与设计落盘 | 无 | S |
| A2 | 跨仓入口/运行态/数据/可观测性契约 | A1 | M |
| A3 | 可观测性规范与日志脱敏基线 | A1 | S |
| A4 | 隔离夹具、故障注入与架构守卫 | A2,A3 | M |
| B1 | `TenantContext`/`TenantResolver` 与租户根 | A4 | M |
| B2 | `StorageLayout`/`MemoryTuning` 与配置访问器 | B1 | M |
| B3 | 记忆/检索/脚本配置去导入快照 | B2 | M |
| B4 | proxy/quality 租户配置与 usage 存储必要改造 | B2 | M |
| B5 | 运行期配置回归、双租户隔离与静态守卫 | B3,B4 | M |
| C1 | `MemoryRuntime`、领域服务 API 与租户注册表 | B5 | M |
| C2 | 内部 IPC 协议、传输、错误/背压与流式进度 | B1,C1 | M |
| C3 | `memory-worker` 进程入口与健康 | C2 | M |
| C4 | `scheduler-worker` 进程入口、租约与状态 | C2 | M |
| C5 | `gateway-edge` 进程入口、租户解析与路由迁移 | C3,C4 | M |
| C6 | 移除 `server_app` 单进程装配与旧入口 | C5 | M |
| C7 | utility 多角色监督与健康聚合 | C5,C6 | M |
| D1 | `sync_store`/`scheduler_state` 与数据契约同步 | C3 | M |
| D2 | 投影映射、事务与 `link.py` 去吞异常 | D1 | M |
| D3 | outbox-first 写路径与物理删除 tombstone | D2 | M |
| D4 | memory-worker 消费/全量扫描/调度与 CLI | D3,C4 | M |
| D5 | 双写故障注入/崩溃/竞态/双租户测试 | D4 | M |
| E1 | `WorkspaceState` 与 `TerminalBackendProtocol` | C7 | S |
| E2 | `WorkspaceDocumentController` 抽取 | E1 | M |
| E3 | `WorkspaceSessionRuntime` 与通知组件 | E2 | M |
| E4 | `WorkspaceMeshService`/命令路由/协议轮询 | E3 | M |
| E5 | `WorkspaceWindowRouter`/Coordinator 与删除旧类 | E4 | M |
| E6 | Workspace 测试、CLI 回归与文档同步 | E5 | M |
| F1 | 聚合状态/指标端点与 `runtime status` CLI | D5,C7 | M |
| F2 | 可观测性验收、故障演练与运维文档 | F1,E6 | M |
| G1 | 独立 Review 1（架构/租户/契约/安全）与修复 | F2 | M |
| G2 | 独立 Review 2（一致性/故障/观测/性能）与修复 | G1 | M |
| G3 | 隔离端到端验证（双租户/故障/宿主/Workspace） | G2 | M |
| G4 | 全量门禁、契约文档同步与状态记录 | G3 | M |

## 各阶段完整计划

### 阶段 0：契约、可观测性与隔离验证基座（A1-A4）

**阶段目标：** 在任何行为迁移前锁定角色边界、入口/运行态/数据/可观测性契约、日志安全规则、故障注入点与隔离测试夹具，避免后续反复改契约。

**范围与交付物：**

- 架构决策文档：角色进程拓扑、租户信封、tenant resolver 扩展点、Qdrant 唯一事实源、outbox-first 语义、错误分类与回滚边界写入 `docs/architecture.md`/`docs/contracts.md`/两仓 README 与 `CLAUDE.md` 同步清单。
- 契约：锁定入口角色清单 `gatewayEdge`/`memoryWorker`/`schedulerWorker`、`contracts/runtime/{gateway-edge,memory-worker,scheduler-worker,token-proxy}.json`、`contracts/data.json` 新文件、`contracts/observability.json` 与 utility 生成常量/副本；`contracts/entries.json` 的最终条目切换与旧 `server` 移除在 C6/C7 与角色模块落地同批原子完成。
- 可观测性基线：JSON 日志字段、禁止字段、trace/request id 传播格式、health/status/metrics 字段、低基数指标命名与脱敏规则。
- 隔离夹具：临时根目录、合成记忆、双租户静态 resolver、进程启动/停止工具、mock LLM 上游、故障注入 hook；AST/契约守卫。

**验收门禁：**

- 新契约校验与生成脚本通过；角色入口清单锁定，旧 `server` 在 C6/C7 前仍可运行，但后续新代码不得再依赖旧单进程入口。
- 日志脱敏守卫能对含记忆正文/凭据的夹具输出失败；隔离夹具不触碰真实 HOME/配置/数据。
- 架构守卫能对非 mcp 依赖 mcp、core 依赖 services、模块级配置/租户常量、edge 直接持有 Qdrant 的夹具报错。

**可观测性要求：** 事件字典先覆盖 `request_received/request_finished`、`ipc_request/ipc_progress/ipc_error`、`outbox_enqueued/outbox_attempt/outbox_quarantined`、`projection_applied/projection_failed`、`scan_started/scan_progress/scan_completed`、`scheduler_tick/scheduler_skip/scheduler_error`、`health_check_failed`、`config_reloaded`；定义必填字段与禁止字段。

**验证：** gateway `--check-contracts`、`--check-config-schema`、架构/契约定向测试；utility `gen-contracts.py --check`、`check-contracts.py`、`check-data-contract.py`。

**回滚：** 阶段 0 只改契约/测试/文档；若契约设计错误，回退契约提交与生成物并重跑生成器；不触碰运行数据。

### 阶段 1：租户内核与配置运行期化（B1-B5）

**阶段目标：** 建立 `TenantContext` 唯一身份边界，彻底消除配置导入期快照与模块级路径/用户/租户常量，并完成 quality/token_proxy 的必要租户化改造。

**范围与交付物：**

- `core/tenant.py`：`TenantContext(tenant_id,user_id,root)`、`TenantContext.default_local()`、`TenantResolver` 接口与本地静态解析；root 校验规范化，防止路径逃逸与跨租户共用。
- `core/settings.py` 仅保留纯常量；`StorageLayout`/`MemoryTuning`/`SummarySettings`/`NotesSettings` 参数化 `from_config(context)`；`core/config.py` 增加带 context 的访问器；删除 `core/embedder.py`、`hot.py`、`recall.py`、`archive.py`、`consolidate.py`、`lifecycle.py`、`network_build.py`、`autocalibrate.py`、`proxy_config.py`、`quality/config.py` 与脚本中的导入期快照/二次冻结。
- `MemoryTuning` 覆盖现有全部调参键且键名不变；布局字段包含 qdrant path、mem0 path、model tag、cold collection、embedder model/spec/dims/cache；`StorageLayout` 与 `MemoryTuning` 分别处理重启生效与下一操作生效。
- quality：`QualitySettings.from_config(context)` 与请求级读取，不修改评分规则、阈值与响应字段；租户配置隔离测试。
- token_proxy：请求期/实例级 `ProxyConfig.from_config(context)`，规则注入/分类器/改写配置按租户隔离；usage SQLite 路径与表按租户根隔离（默认租户兼容原路径），不改变协议转换、失败分类、重试与日志语义；新增结构化观测事件。
- 静态守卫：禁止模块顶层读取 `core.config`/env 生成快照、禁止函数默认参数引用配置值、禁止模块级默认租户/用户/数据路径常量；双租户隔离回归。

**验收门禁：**

- 导入 `core.settings`/`core.tenant`/`core.embedder`/memory/retrieval/proxy/quality 模块不读取 YAML/env、不创建客户端、不触碰磁盘。
- 同一进程内两个 `TenantContext` 的存储根、collection、embedder cache、notes/user、proxy/quality 配置、usage DB 完全隔离；默认租户布局与现有默认路径一致。
- 导入后修改 env/YAML，下一操作读取新调参；布局/模型变化需下一次显式构造/角色重启生效。
- 配置 schema 检查识别全部访问器，契约未新增用户配置键；proxy/quality 现有行为测试全绿。

**可观测性要求：** 配置解析记录 `config_resolved`（只含键名、来源类型、摘要哈希，不含值）；租户解析失败、布局校验失败、迁移/隔离事件结构化记录；proxy/quality 请求包含 `tenant_id`、`request_id`、耗时与结果分类，不记录正文/密钥。

**验证：** gateway 配置/租户/proxy/quality/架构定向测试、`ruff`、`mypy`、`--check-config-schema`；utility 配置契约测试。

**回滚：** 回退阶段 1 提交并用 `git revert` 恢复旧配置常量；旧数据未写入新格式，无需数据回滚；新增默认租户文件可移入废纸篓。

### 阶段 2：角色进程、内部 IPC 与宿主监督（C1-C7）

**阶段目标：** 真正拆出角色进程边界：edge 无领域存储状态，memory-worker 独占记忆存储与图库，scheduler-worker 独占调度租约，统一经 IPC 携带租户上下文与追踪；utility 监督本地默认租户的多角色生命周期。

**范围与交付物：**

- `services/runtime/registry.py` + `services/memory/runtime.py`：`MemoryRuntime` 显式 start/stop/reopen，持有租户 Qdrant 冷/热客户端与本地锁清理；服务领域 API 从协议 handler 抽离。
- `services/ipc/`：JSON 信封 `{request_id, trace_id, tenant, method, params, deadline_ms}`；响应/进度/错误帧；UDS 默认、HTTP loopback/UDS 可选；`ipc_timeout`/`ipc_cancelled`/`ipc_payload_too_large`/`overloaded`/`worker_unavailable`/`tenant_invalid` 错误；并发/帧/队列预算与取消；流式进度供 MCP 通知桥接。
- `memory-worker`：按租户注册 `MemoryRuntime` 与领域服务；内部 RPC 服务端；健康/状态/指标；连续 outbox 消费循环骨架（阶段 3 接完整投影）；本地 Qdrant 锁保护；每租户单活跃 worker 租约/锁。
- `scheduler-worker`：按租户 `SchedulerRuntime`/任务目录/租约/心跳/停止 2 s；通过内部 IPC 调 memory-worker 触发任务；`schedule_status` 租户作用域；多实例竞争租约测试。
- `gateway-edge`：MCP/REST/Mesh 外部协议、`TenantResolver`、租户路由到 memory-worker 客户端；LLM/prompt/read_url/search/quality 等无状态能力按租户配置执行；prompt 缓存按租户 key、reload 按租户失效；mesh 注册表/路由按租户隔离；不 import/持有 Qdrant、图库、同步库、调度器。
- 旧 `services/mcp/server.py`/`server_app.py` 移除或只保留外部协议组装的薄模块，不保留单进程内存初始化路径；`contracts/entries.json` 角色入口与新模块一致。
- utility：`GatewayEntry`/`GatewayRuntimeContract` 新角色入口与环境变量；`PythonDaemon` 支持 UDS/HTTP 健康端点与角色配置；新增 `GatewayProcessSupervisor` 监督 edge/memory/scheduler，启动顺序、单角色崩溃重启、停止等待无孤儿、聚合状态供 `MCPProcessManager`/菜单/EventBus 使用；不新增用户配置键，不保留旧单一 server 启动路径。
- `summarize`/`graphIndexer`/`memorySnapshot`：适配默认租户上下文与配置访问器；`memorySnapshot` 通过租户布局/上下文；接口与入口名同步契约。

**验收门禁：**

- 导入任一角色模块无配置读取、无客户端创建、无磁盘状态；`gateway-edge` 代码无 Qdrant/图库/`memory_sync` 直接引用（AST 守卫）。
- 默认租户本地模式下，MCP 工具、REST 路由、mesh 行为与现有测试一致；多租户静态 resolver 下两个租户请求路由到各自 worker/runtime，互不共享 collection、图库、队列、prompt 缓存、mesh 状态。
- 停止应用时三个角色与 token-proxy 全部退出，无端口/socket/锁残留；worker 崩溃后 supervisor 重启并恢复健康，edge 请求超时/错误可观测。
- 内部 IPC 超时、取消、超大帧、满队列、断连、worker 重启测试通过；MCP 进度通知不丢失。

**可观测性要求：** edge 记录请求/路由/上游耗时/错误；memory-worker 记录 RPC、运行时启停、锁冲突、恢复；scheduler-worker 记录 tick、租约竞争、跳过/错误；IPC 传播 `request_id`/`trace_id`，日志输出各角色独立文件与聚合状态；`/health` 保持既有 `status`/`service` 字段并新增组件状态与 `ready` 聚合（additive）。

**验证：** gateway 角色/IPC/租户/运行时定向测试与全量单测、ruff、mypy、契约检查；utility `swift build`、supervisor 单测、`run-tests.sh`、`e2e-settings.sh`、`gen-contracts.py --check`。

**回滚：** 因旧入口已删除，回滚需整套 `git revert` 阶段 2 提交并恢复旧 wheel/宿主启动方式；切换前对 `GATEWAY_HOME` 做 `VACUUM INTO`/目录备份，回滚时停止新角色、恢复旧 venv/应用并重启；不迁移/不删除既有 Qdrant 与图库。

### 阶段 3：outbox-first 一致性与对账闭环（D1-D5）

**阶段目标：** 关闭双写无对账：写入前先持久化意图，Qdrant 为事实源，memory-worker 幂等投影到图库，tombstone 约束删除，全量扫描与 CLI 兜底所有崩溃/漏项。

**范围与交付物：**

- `SyncStore`/`scheduler_state`：租户作用域 SQLite（WAL、busy_timeout 5 s、lease 60 s、backoff 5 s→3600 s、20 次 quarantine）；表覆盖 outbox、tombstone、scan、scan_seen、orphan、state；数据契约同步 `DATA_FILES`/`contracts/data.json`/utility `ArchiveScope`。
- 投影：`project_payload(context, layer, payload)` 纯映射；`apply_projection(connection, context, record)` 单 SQLite 事务写节点与 owned 边、合并 metadata；`link.py` 不再吞异常；旧 v10 数据与 additive metadata 兼容。
- outbox-first 写路径：所有热/冷/归档/恢复/状态/consolidate/整理写入前调用 `enqueue_intent` 持久化意图；Qdrant 主写入失败时意图保持可观察、worker 按 primary 当前状态重投影；物理 purge 先写 tombstone，outbox 不可写 fail closed；写入成功立即尝试投影但不阻塞主响应。
- worker：memory-worker 持续消费 outbox（100 jobs/轮）、执行全量扫描（256 points/页、cursor/scan_id 续跑）、两轮确认+单点复核才判 orphan（无 tombstone 只隔离告警）；scheduler-worker 定时触发 scan/reconcile/queue drain；`scripts/reconcile_memory_projection.py` 支持 `--tenant-id`/`--dry-run`/`--apply`/`--scan`/`--limit`/`--cursor`/`--requeue-quarantine` 并输出 `truncated`/`remaining`/`next_cursor`/`scan_id`/`status`。
- 故障测试：primary 成功/意图成功/投影失败、节点成功边失败、Qdrant 失败、tombstone 窗口、崩溃各阶段、重复/乱序/并发/租约过期、扫描中断/恢复、SQLite 损坏/锁失败、双租户隔离、旧版本读新 metadata。

**验收门禁：**

- 任意双写故障后最终投影与 Qdrant 当前状态一致，无半投影、无重复副作用、无任务丢失；quarantine 可见可重排。
- 物理删除前 tombstone 已持久化到磁盘；outbox 不可写时删除被拒绝并有可见错误；无 tombstone 的孤儿不自动删除。
- 队列/扫描/租约/退避/分页/续跑数值与预算表一致；两租户 outbox/图库/扫描互不串数据。

**可观测性要求：** 事件包含 `job_id`/`layer`/`source_id` 摘要/`attempt`/`duration_ms`/`queue_depth`/`quarantine_count`/`scan_id`/`cursor`/`orphan_candidates`；日志不输出记忆正文；状态接口暴露队列队列长度、最老任务年龄、投影失败率、扫描进度与完成时间。

**验证：** 记忆 sync/projection/写入/归档/整理故障注入测试、mypy、ruff、`--check-contracts`、data contract 双仓校验、CLI 冒烟。

**回滚：** 移入废纸篓当前租户 `memory_sync.sqlite` 与 `scheduler_state.sqlite`，`git revert` 阶段 3 提交，运行既有 `repair_memory_graph.py --apply`/快照恢复；不删除 v10 图库；删除操作的 tombstone 文件保留审计。

### 阶段 4：WorkspaceManager 拆分（E1-E6）

**阶段目标：** 删除 1192 行 `@MainActor` 单例，按文档、会话、通知、窗口、Mesh、协议轮询拆为单一职责组件，保持恢复、挂载、通知、Mesh 定时与 CLI 行为不变。

**范围与交付物：**

- `WorkspaceState`/`WorkspaceSessionSummary`/`WorkspaceStateObserving` 迁出；`TerminalBackendProtocol` 注入 `TmuxNotificationTap`。
- `WorkspaceDocumentController`、`WorkspaceSessionRuntime`、`WorkspaceNotificationPresenter`、`WorkspaceWindowRouter`、`WorkspaceCoordinator`、`WorkspaceMeshService`、`WorkspaceMeshCommandRouter`、`WorkspaceProtocolWatcher`。
- 更新 `AppDelegate`、`MenuBarManager`、`WorkspaceWindowController` 调用；删除 `WorkspaceManager.swift`，不保留类型别名/转发扩展。
- 组件单测覆盖：首次加载/迁移/重归因/恢复计划/损坏隔离、fake backend 挂载顺序/退出清理/目录刷新、3 s 通知去重/聚焦抑制、Mesh control start 一次性命令/task/reply 队列/定时 2 s/30 s/15 s/15 次/`meshRetryLimit=30`、协议变更刷新；CLI `workspace-check --state/--roundtrip/--restore --live` 与 `workspace enable/disable` 回归。

**验收门禁：**

- `WorkspaceManager.swift` 删除且全仓无符号/别名/转发 extension；外部调用全部改为 `WorkspaceCoordinator.shared`。
- 现有 `WorkspaceProtocolTests`/`WorkspaceMeshTests` 与新增组件单测、`workspace-check`、文档契约脚本通过；`swift build`、`run-tests.sh` 通过。
- 恢复失败 `didRestore=false` 保留待重试、未恢复 session 不被裁剪、通知去重与聚焦抑制、Mesh 定时与重试语义与拆分前一致。

**可观测性要求：** Workspace 组件保留既有 `debugLog` 类别键与关键状态迁移日志（恢复、挂载、分离、通知抑制、Mesh 重试、协议刷新）；错误日志不输出工作区路径以外的私人内容；新增日志字段可被既有日志查看链路消费。

**验证：** `swift build`、`swift test`、`bash scripts/run-tests.sh`、`python3 scripts/check-doc-contracts.py`、`swift run utility workspace-check ...`。

**回滚：** `git revert` 阶段 4 提交恢复 `WorkspaceManager.swift` 与调用方；`workspaces.json`/`terminal-sessions.json` 格式未变，无需数据回滚。

### 阶段 5：可观测性收口与运行运维（F1-F2）

**阶段目标：** 把角色健康、IPC、outbox/扫描、调度租约、token-proxy/quality 指标聚合为可查询的运行态，完成故障演练与运维文档，确保所有异常可定位且不泄露内容。

**范围与交付物：**

- `core/observability.py` 与各角色接入：日志 JSON schema、trace 传播、低基数指标注册表、日志脱敏；`logs/` 按角色分文件并保持现有日志查看兼容。
- edge `GET /health`（additive 组件状态/ready）、`GET /api/runtime/status`（租户作用域：角色、worker、队列、扫描、调度、IPC 统计）、`GET /metrics`（低基数 Prometheus 文本，无 tenant/user/内容高基数标签）；凭据/回环访问规则与现有 REST/mesh 一致。
- CLI `agent-gateway runtime status --json [--tenant-id]`、`runtime health`；与 `reconcile_memory_projection.py --status` 对齐字段。
- 故障演练：worker 卡死/崩溃/重启、IPC 超时/断连、outbox 积压/quarantine、SQLite 锁冲突、租约接管、日志脱敏、状态聚合超时返回 partial；演练在隔离环境执行并记录结果。
- 运维文档：角色拓扑、端口/socket、启动顺序、健康判断、log/status/metrics 字段、故障处理、多租户部署与共享 Qdrant 配置说明、备份与回滚步骤。

**验收门禁：**

- 管理员/测试可通过 status/health/metrics/CLI 观察角色状态、队列积压、quarantine、扫描进度、调度租约、IPC 错误率与耗时；任一角色不可用时状态在 1 s 查询超时内返回 partial 且不影响 edge 主路径。
- 日志扫描测试证明无记忆正文/查询正文/提示词/凭据/文件内容；指标无高基数标签；事件字典与文档一致。
- 故障演练全部通过并留下日志/状态快照；运维文档步骤可独立执行。

**可观测性要求：** 本阶段本身就是验收；所有阶段事件必须能在聚合状态或日志中定位到 `request_id`/`trace_id`/`job_id`/`tenant_id`，且失败有 `error_code` 与重试/隔离状态。

**验证：** gateway 观测契约/脱敏/状态/CLI 测试、全量单测、ruff、mypy；utility 日志/健康检查相关测试；隔离环境故障演练脚本。

**回滚：** 观测字段为 additive；若新端点/指标影响协议契约，回退 `contracts/observability.json` 与路由提交并重新生成常量；日志格式回退不影响数据文件，但需保留故障演练记录。

### 阶段 6：两轮独立 Review、修复与隔离端到端验证（G1-G4）

**阶段目标：** 通过至少两轮独立 Review 和隔离端到端验证证明四项观察项、多租户边界、进程拆分、一致性、可观测性与 Workspace 拆分全部达到一次交付标准。

**范围与交付物：**

- Review 1（独立审查者）：架构/租户隔离/进程边界/契约/数据迁移/安全与隐私/文档一致性；报告落盘 `reviews/review-1.md`。
- 修复 Review 1 全部阻断/应修项并补回归测试；记录修复与复核结果。
- Review 2（独立审查者）：outbox-first 一致性/崩溃竞态/扫描/进程监督/IPC/可观测性/性能预算/回滚可执行性；报告落盘 `reviews/review-2.md`。
- 修复 Review 2 全部阻断/应修项并复核关闭；记录 closure。
- 隔离端到端验证：临时 `HOME`/`GATEWAY_HOME`/缓存与 Qdrant/图库，合成数据与本地 mock LLM；验证默认租户本地 supervisor 全链路、双租户隔离与双 worker 路由、worker 崩溃重启、outbox 崩溃窗口与扫描续跑、purge tombstone、REST/MCP/Mesh、quality/token-proxy、Workspace 单测与 CLI、停止无孤儿。
- 全量门禁：两仓格式/静态/类型/测试/契约/配置 schema/数据契约/文档契约/过拟合检查；同步 README 双语、CLAUDE、docs/architecture、ARCH 契约生成物与 `.agent/status.md`；仅在用户确认后提交推送。

**验收门禁：**

- Review 1/2 报告与修复闭环齐全，所有阻断/应修项关闭；无未解释的遗留半成品、旧入口/旧类/旧配置快照。
- 隔离端到端全部场景通过并留存命令输出/日志摘要；生产凭据与数据零访问。
- 双仓全量门禁与契约检查退出码 0；新增数据文件归档校验一致；可观测性文档与实际字段一致。

**可观测性要求：** 端到端验证需检查关键日志/status/metrics 断言（请求关联、队列/扫描状态、调度租约、IPC 错误、无敏感字段泄漏）；Review 需核对文档/契约中的可观测性承诺与实际输出一致。

**验证：** 按全局约束列出命令与隔离脚本；`git status`/diff 核对；Review 报告与 closure 文件。

**回滚：** 每个阶段保持可 `git revert` 的提交边界；最终若批准前发现阻断，停止交付并按阶段回滚到最近稳定提交，保留迁移备份与回滚记录。

## 检查点

### 检查点 A（阶段 0 后）

- [ ] 入口/运行态/数据/可观测性契约与生成物一致；架构守卫、日志脱敏守卫、隔离夹具基线通过
- [ ] 旧 `server` 入口不再作为后续实现依赖，新角色入口契约已锁定

### 检查点 B（阶段 1 后）

- [ ] 所有配置导入无副作用；双租户布局/调参/用户/notes/proxy/quality/usage 隔离通过
- [ ] `--check-config-schema`、mypy、ruff、配置与架构测试通过

### 检查点 C（阶段 2 后）

- [ ] 三角色 + token-proxy 独立启动/停止/崩溃恢复；edge 无领域存储状态；IPC/租约/健康聚合测试通过
- [ ] utility supervisor 管理多角色无孤儿；默认租户 MCP/REST/Mesh 行为回归通过

### 检查点 D（阶段 3 后）

- [ ] outbox-first 写入/投影/扫描/退避/quarantine/CLI 收敛；双租户隔离与数据契约通过
- [ ] 故障注入测试覆盖崩溃、乱序、锁冲突、半投影、tombstone 窗口

### 检查点 E（阶段 4 后）

- [ ] `WorkspaceManager.swift` 删除，无 shim；组件单测、既有 Workspace 测试、CLI 与文档契约通过

### 检查点 F（阶段 5-6 后）

- [ ] 状态/指标/日志/CLI 可观测性验收与故障演练通过
- [ ] 两轮独立 Review 关闭、隔离端到端 L3 通过、双仓全量门禁与契约文档同步完成

## 未覆盖输入类

| 输入或条件 | 期望行为 | 对应测试任务 |
|---|---|---|
| Qdrant 本地目录被另一进程锁定 | memory-worker 启动失败/降级并输出 `storage_locked`，不抢占或损坏存储 | C3、D5 |
| worker 崩溃/卡死/重启 | supervisor 重启角色，edge 请求超时返回 `worker_unavailable`，状态显示组件恢复 | C7、F2、G3 |
| IPC 超大帧/超时/断连/取消 | 拒收或返回错误/取消，不泄漏连接/任务；客户端可重试 | C2、F2 |
| outbox SQLite 损坏/只读/锁满 | 隔离损坏库并重建；不可逆删除 fail closed；任务下轮重试 | D1、D5 |
| 投影/扫描中崩溃、乱序、重复、跨租户同 source_id | 幂等收敛，tombstone/代际保护，不跨租户覆盖 | D2-D5 |
| 旧版本读写 v10 图库/新 metadata/新 SQLite | 旧版本忽略未知键或按旧路径运行；新版扫描修复被覆盖键，不删旧库 | D5、G3 |
| 多租户 resolver 缺失/租户不存在/路径逃逸 | 返回 `tenant_invalid`/拒绝请求，不回退默认租户 | B1、C5、G3 |
| 配置缺失/非法/运行期变化 | 沿用 env→租户 YAML→默认与现有校验错误；布局/模型变化需重启角色 | B2-B5 |
| token_proxy/quality 租户配置变化、usage 迁移 | 下一请求生效，usage 隔离与默认兼容，协议/评分行为不变 | B4、F2、G3 |
| Workspace backend 不可用/恢复中断/通知聚焦/并发 control start | 与拆分前语义一致，错误可恢复 | E1-E6 |

## 风险与回滚

| 风险 | 影响 | 缓解 | 回滚 |
|---|---|---|---|
| 进程拆分引入 IPC/启动/健康复杂度，宿主出现孤儿或重启风暴 | 高 | 显式启动顺序/就绪/健康聚合/停止超时；fake daemon + 真实进程测试；崩溃重启上限与退避 | `git revert` 阶段 2 提交，停止新角色进程（`kill` 按 supervisor 记录的 PID 清理并校验 socket/端口释放），恢复旧 wheel 与宿主应用，重启旧入口 |
| 租户上下文遗漏或路径逃逸导致跨租户读写 | 极高 | `TenantContext` 必传、禁止模块级常量守卫、双租户测试、路径规范化校验、AST 守卫 | 立即停止服务，`git revert` 阶段 1-3 提交；将受影响租户目录与 `memory_sync.sqlite` 备份后人工隔离审计，禁止删除原 Qdrant/图库 |
| outbox-first 在 Qdrant 主写与策略之间出现延迟/重排导致投影滞后 | 高 | 意图持久化先于主写、worker 从 primary 当前状态投影、tombstone 代际、扫描/CLI 兜底；故障注入 | 移入废纸篓当前 `memory_sync.sqlite`/`scheduler_state.sqlite`，`git revert` 投影提交，运行既有 `repair_memory_graph.py --apply` 与快照恢复；不删除图库 |
| 新增数据文件未同步归档/契约导致宿主校验失败 | 中 | 同批导出 `contracts/data.json`、同步 `Sources/Gateway/data.json` 与 `ArchiveScope`，运行数据契约检查 | 回退契约副本/生成物提交，恢复旧 data.json 并重跑 `gen-contracts.py`；运行数据文件按备份保留 |
| 配置运行期化遗漏消费者导致同进程路径/collection 不一致 | 高 | AST 守卫 + 全量测试 + 同配置解释测试 + 双租户布局测试 | `git revert` 配置提交，重启角色使用旧配置常量；不迁移已有数据 |
| quality/token_proxy 必要改造触碰既有业务行为 | 中 | 明确只做配置/租户/存储/观测；既有行为测试锁；diff Review 专项 | `git revert` 阶段 1/2 相关提交，单独恢复 proxy/quality 旧实现，其他架构改动不动；usage DB 备份后回退 |
| 进程/任务拆分导致 7 项工作压缩成半成品 | 高 | 阶段门禁不跳过、每任务验收、检查点 A-F、Review 1/2 独立把关 | 按检查点回退到最近稳定提交，不继续打补丁；保留隔离环境日志与 Review 报告 |
| 日志/状态泄露记忆正文、密钥或用户信息 | 高 | 脱敏白名单/禁止字段守卫、契约审查、Review 安全项、演练断言 | 立即关闭外泄日志/端点，`git revert` 观测提交，轮转/移入废纸篓受影响日志文件，审计访问范围 |

## 开放问题

无。多租户产品面（租户管理后台、认证/授权/计费/配额）不在本批；`TenantResolver` 扩展点、租户根配置与角色部署拓扑保证后续接入，不静默用默认租户替代缺失身份。quality/token_proxy 只做必要改造。

## 批准记录

- 状态：已取代（由 `2026-12-25-gateway-multitenant` 取代）
- 批准人：用户
- 批准时间：2026-12-25（用户确认扩展并取代旧计划）
