# agent-gateway 多租户/多用户/分层记忆 任务清单

总纲与设计见 [plan.md](plan.md)。本清单为可勾选执行任务，每个任务给出文件、接口、验收、验证与步骤。每阶段以 G 任务收口（G0-G4）：可观测性验收、暴力测试、实跑、影响点检查（`project_impact`）、两次独立 Review、VM `utility-env` 隔离 E2E、个人与租户实测、门禁与提交推送；缺一项不得进入下一阶段。仓库路径约定：命令中的 `../agent-gateway` 与相对路径以 utility 仓根为工作目录；下文的 `src/...`、`tests/...` 指 agent-gateway 仓，`Sources/...` 指 utility 仓。

## 阶段 0：基座（T0-T5）

- [x] T0 旧计划归档与取代记录（依赖：无，规模：XS）
- [x] T1 身份/作用域契约与数据模型（依赖：T0，规模：M）
- [x] T2 schema v12：scopes 表、scope 列与旧数据回填（依赖：T1，规模：M）
- [x] T3 项目统一配置 `.agent-gateway/config.json`（依赖：T1，规模：M）
- [x] T4 JWT 验签器、auth mode 与安全默认值（依赖：T1，规模：M）
- [x] T5 租户启动安全校验、mesh 租户标识与 gatewayId（依赖：T4，规模：M）
- [x] G0 阶段 0 收口：可观测性/暴力测试/实跑/影响点/两次 Review/VM E2E/实测/提交推送（依赖：T5，规模：M）

### T0 旧计划归档与取代记录

**文件**

- 移动：`.agent/plans/2026-12-24-architecture-observations` → `.agent/plans/archive/2026-12-24-architecture-observations`
- 修改：归档后 `plan.md:11` 计划状态改为 `已取代（由 2026-12-25-gateway-multitenant 取代）`，`批准记录` 补注 `2026-12-25 用户确认扩展并取代`

**接口**

- 消费：用户 2026-12-25 决定「扩展并取代旧计划」
- 产出：归档路径、旧计划状态标记

**验收**

- [x] 归档目录存在且旧计划 `plan.md` 状态为已取代，无未提交冲突
- [x] 新计划 `plan.md` 保留「依据」中对旧计划的引用

**验证**

- 命令：`ls .agent/plans/archive/2026-12-24-architecture-observations/plan.md && grep -n "已取代" .agent/plans/archive/2026-12-24-architecture-observations/plan.md`
- 期望：路径存在且输出 `已取代`

**依赖 / 规模**：无 / XS

- [x] 步骤 1：核对旧计划状态与任务勾选（全部未勾选、待批准），记录当前基线代码已落地部分
- [x] 步骤 2：`mv` 旧计划目录到 `.agent/plans/archive/`，不删除
- [x] 步骤 3：更新归档 `plan.md` 状态与批准记录
- [x] 步骤 4：运行验证命令确认

### T1 身份/作用域契约与数据模型

**文件**

- 新建：`agent-gateway/src/agent_gateway/core/principal.py`
- 修改：`agent-gateway/src/agent_gateway/core/conventions.py`、`core/config_schema.py`、`cli/contracts.py`
- 新建测试：`agent-gateway/tests/test_principal_scope.py`

**接口**

- 产出：`Principal(tenant_id: str, user_id: str, agent_id: str, actor_id: str, run_id: str, roles: tuple[str,...], readable_scope_ids: tuple[str,...], active_scope_id: str, issuer: str, token_id: str)`（frozen dataclass）
- 产出：`ScopeRef(tenant_id: str, scope_id: str, user_id: str)`（frozen）
- 产出：`ScopeFilter(tenant_id: str, readable_scope_ids: tuple[str,...], active_scope_id: str, mode: Literal["personal","authorized","global"])`，`contains(scope_id) -> bool`、`to_qdrant_filter() -> dict`
- 产出：错误码 `unauthorized`、`invalid_token`、`scope_invalid`、`cross_scope_denied`、`project_path_denied`、`project_config_invalid` 登记到 `conventions.py` 并导出
- 产出：配置键（`config_schema` 登记）：`server.auth.mode`（`local|jwt`）、`server.auth.jwt.issuer`、`server.auth.jwt.audience`、`server.auth.jwt.jwksUrl`、`server.auth.jwt.jwksFile`、`server.auth.jwt.algorithms`、`server.auth.jwt.clockSkewSeconds`、`server.auth.jwt.tenantClaim`、`server.auth.jwt.userClaim`、`server.auth.jwt.scopeClaim`、`server.auth.jwt.agentClaim`、`retrieval.mode`（`personal|authorized|global`）

**验收**

- [x] `Principal`/`ScopeRef`/`ScopeFilter` 校验空值、路径分隔符与跨租户组合并抛 `ScopeError(code="scope_invalid")`
- [x] 新配置键全部在 `config_schema` 登记且 schema 检查通过
- [x] 错误码在 `conventions.json` 与默认配置文档中可查

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_principal_scope && .venv/bin/agent-gateway --check-config-schema`
- 期望：测试 PASS、schema 检查退出码 0

**依赖 / 规模**：T0 / M

- [x] 步骤 1：写失败测试，覆盖冻结类型、校验拒绝、错误码
- [x] 步骤 2：运行验证命令确认失败
- [x] 步骤 3：实现 `core/principal.py`、登记错误码与配置键、导出契约
- [x] 步骤 4：运行测试与 schema 检查确认通过
- [x] 步骤 5：运行 `ruff format --check src tests && ruff check src tests && .venv/bin/mypy`

### T2 schema v12：scopes 表、scope 列与旧数据回填

**文件**

- 修改：`agent-gateway/src/agent_gateway/core/storage.py`（`MEMORY_SCHEMA_VERSION = 12` 与迁移列表）、`services/memory/store.py`（建表与迁移执行）、`core/storage.py DATA_FILES`、`contracts/data.json`
- 新建：`agent-gateway/scripts/migrate_memory_scope.py`
- 新建测试：`agent-gateway/tests/test_schema_v12_migration.py`

**接口**

- 产出：`ensure_default_scopes(connection, tenant_id: str, user_id: str) -> list[str]` 返回 `[tenant:<tid>, tenant_public:<tid>, personal:<uid>]` 对应 `scopes` 行
- 产出：`migrate_v12(connection, default_scope_id: str, cursor: str | None = None, limit: int = 500) -> {"truncated": bool, "remaining": int, "next_cursor": str | None}`
- 产出：CLI `scripts/migrate_memory_scope.py --db <path> --default-scope <scope_id> [--dry-run] [--apply] [--limit N] [--cursor C] [--tenant-id ID] [--default-scope-name NAME]`
- 新表 `scopes(scope_id PK, tenant_id, scope_type, parent_scope_id, owner_user_id, name, config_json, created_at, updated_at)`、`networks(network_id PK, tenant_id, scope_id, parent_network_id, kind, status, config_json, created_at, updated_at)`
- 新列：`memory_nodes(owner_scope_id, visibility_scope_id, promoted_from_scope_id)`、`memory_edges(scope_id, cross_scope)`、`entities(scope_id)` 唯一改 `(scope_id, name)`、`entity_aliases(scope_id)` 唯一 `(alias_key, scope_id)`、`anchors` 主键改 `(entity_id, scope_id)`、`anchor_summaries` 主键改 `(anchor_id, scope_id, lang)`、`fact_embeddings(scope_id)`、`neurons(network_id, scope_id)`、`synapses(network_id, scope_id, cross_scope)`、`memory_activation/activation_buffer/replay_runs(network_id, scope_id)`
- 索引：`idx_nodes_owner_scope(owner_scope_id, layer, status)`、`idx_edges_scope(scope_id, cross_scope)`、`idx_nodes_visibility(visibility_scope_id)`、`idx_synapses_network(network_id)`

**验收**

- [x] 对 v11 备份库执行迁移前已有 `VACUUM INTO <db>.pre-scope-<ts>` 备份，备份失败中止且不写新列
- [x] 迁移后旧节点/边/实体/锚点/self/摘要均非空 scope，默认个人 scope 行数与原行数一致；重复执行幂等
- [x] 中途中断后用 `--cursor` 续跑，最终行数与一次跑完一致，输出 `truncated/remaining/next_cursor`

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_schema_v12_migration && python3 scripts/check_overfitting.py`
- 期望：测试 PASS、0 findings

**依赖 / 规模**：T1 / M

- [x] 步骤 1：构造 v11 fixture 测试，断言备份、列、唯一约束、回填、幂等、续跑
- [x] 步骤 2：运行测试确认失败
- [x] 步骤 3：实现迁移、store schema、`migrate_memory_scope.py` 与契约更新
- [x] 步骤 4：运行测试与 `--check-contracts` 确认通过
- [x] 步骤 5：运行 ruff/mypy/overfitting

### T3 项目统一配置 `.agent-gateway/config.json`

**文件**

- 新建：`agent-gateway/src/agent_gateway/core/project_config.py`
- 修改：`agent-gateway/src/agent_gateway/core/project_paths.py`、`services/graph/project_scan.py:50-93`、`services/graph/indexer.py:255-332`、`cli/runtime_contracts.py:225-263`
- 修改 utility：`Sources/Scanner/ScannerConfig.swift:3-55`
- 新建测试：`agent-gateway/tests/test_project_config.py`

**接口**

- 产出：`ProjectConfig(version: int, project_id: str, project_name: str, tenant: str, organization: str, department: str, owner: str, memory_scope: str, retrieval_mode: str, llm_provider_profile: str, graph_includes: tuple[str,...], graph_excludes: tuple[str,...], graph_languages: tuple[str,...], unknown: dict[str, JsonValue])`
- 产出：`load_project_config(project_root: str) -> ProjectConfig`（按 `(path, mtime_ns, size)` 热重载；解析失败返回默认配置并记 `project_config_invalid`，不抛异常到主路径）
- 产出：`project_config_path(project_root: str) -> str`
- JSON v2 字段：`{"version":2,"project":{"id":"","name":""},"ownership":{"tenant":"","organization":"","department":"","owner":""},"memory":{"scope":"personal","retrievalMode":"personal"},"llm":{"providerProfile":""},"graph":{"includes":[],"excludes":[],"languages":[]}}`；读取 v1 顶层 `includes/excludes/languages` 映射为 `graph.*`；写出 v2 时同步保留旧顶层三字段镜像
- 凭据禁止键：键名匹配 `token|secret|password|apiKey|authorization`（大小写不敏感）时记录 `project_config_secret_rejected` 并忽略该键

**验收**

- [x] v1 与 v2 文件读取结果一致；未知字段进入 `unknown` 且不影响解析；损坏 JSON 返回默认配置并记日志
- [x] 全量 graph sync 与增量索引都应用同一 includes/excludes/languages 结果
- [x] utility `ScannerConfig` 读取 `languages` 与 `graph.*`，与 gateway 对同一 fixture 输出一致

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_project_config && .venv/bin/agent-gateway --check-contracts`
- 期望：测试 PASS、契约一致

**依赖 / 规模**：T1 / M

- [x] 步骤 1：写 v1/v2/损坏/敏感键 fixture 测试与增量索引测试
- [x] 步骤 2：运行确认失败
- [x] 步骤 3：实现 `project_config.py`、接入 `project_scan`/`indexer`/`project_paths`、更新契约与 `ScannerConfig.swift`
- [x] 步骤 4：运行测试、契约检查与 utility `swift build`
- [x] 步骤 5：运行两仓格式/静态检查

### T4 JWT 验签器、auth mode 与安全默认值

**文件**

- 新建：`agent-gateway/src/agent_gateway/core/auth.py`
- 修改：`agent-gateway/src/agent_gateway/services/edge/app.py:39-60,181-201,298-326`、`services/edge/server.py:59-84`、`services/mesh/api.py:258-305`、`pyproject.toml`、`requirements.lock`
- 新建测试：`agent-gateway/tests/test_auth_jwt.py`

**接口**

- 新增依赖：`PyJWT>=2.8,<3` 与 `cryptography`（同步 `pyproject.toml`/`requirements.lock`，经仓库依赖安装与测试验证）
- 产出：`authenticate_request(handler, context_loader) -> Principal`：`local` 模式仅允许回环来源并返回本地 `Principal`（`agent_id` 仅作标签）；`jwt` 模式验签 `Authorization: Bearer <token>`，校验签名、`exp/nbf`（`clockSkewSeconds`）、`iss`、`aud`、必需 claims（tenant/user/scope），失败抛 `AuthError(code)` 映射 `401 invalid_token`/`unauthorized`
- 产出：`JwksCache(ttl_seconds=300, max_stale_seconds=900, fetch_timeout=3.0, min_refresh_interval=60)`，未知 kid 强刷限频 1 次/60 s
- `edge/app.py`：所有路由先经认证；`x-tenant-id`/`x-user-id`/`x-agent-id` 不再作为身份依据（JWT 存在时被覆盖，JWT 模式缺失即拒绝）；`build_asgi(enforce_security=True)` 默认安全；`server.mesh.token` 只用于 gateway 间 mesh
- 配置：`auth.mode` 从租户根 `agent-gateway.yaml` 读取；`jwt` 模式缺 issuer/audience/jwks 配置时启动失败

**验收**

- [x] JWT 正反用例：有效 RS256/ES256 通过；过期、未生效、错签、错 iss/aud、未知 kid、缺 claim、JWKS 不可用且缓存过期均返回对应 401 错误码
- [x] `local` 模式仅回环可用，非回环无有效 JWT 时拒绝启动/拒绝请求；`enforce_security` 默认拒绝
- [x] 伪造 `x-user-id`/`x-agent-id` 无法改变 Principal；日志不含 token 原文

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_auth_jwt && .venv/bin/agent-gateway --check-contracts`
- 期望：测试 PASS、契约一致

**依赖 / 规模**：T1 / M

- [x] 步骤 1：写使用本地测试密钥签发 JWT 的正反测试与 JWKS mock 测试
- [x] 步骤 2：运行确认失败
- [x] 步骤 3：实现 `core/auth.py`、接入 edge 与 mesh 中间件、更新依赖与配置 schema/契约
- [x] 步骤 4：运行测试与契约检查确认通过
- [x] 步骤 5：运行 ruff/mypy

### T5 租户启动安全校验、mesh 租户标识与 gatewayId

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/edge/server.py:121-136`、`services/mesh/transport.py:180-190,210-262`、`services/mesh/settings.py:62-77`、`services/edge/mesh_runtime.py:24-50`
- 测试：`agent-gateway/tests/test_tenant_startup_security.py`

**接口**

- 产出：`validate_tenant_security(contexts) -> None`：启动时检查每个租户的 auth 配置（命名租户必须有 JWT 配置或显式 `local` 且仅回环）；不满足抛 `AuthConfigError` 退出码非 0
- `mesh/transport.py` 出站请求附加 `x-tenant-id`/`x-issuer`（来自当前租户上下文，非客户端输入）；peer 配置按租户绑定 token
- `gatewayId` 在多租户下必须显式配置或自动派生 `gw-<tenant_hash>-<host>`，无重复

**验收**

- [x] 多租户缺失 JWT 配置、重复 gatewayId、端口/路由冲突时启动失败并给出错误码
- [x] mesh 出站携带当前租户标识，多租户入站可解析到目标租户；跨租户 peer token 不匹配返回 `unauthorized`
- [x] 单租户 local 启动行为无回归

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_tenant_startup_security`
- 期望：测试 PASS

**依赖 / 规模**：T4 / M

- [x] 步骤 1：写启动校验与 mesh 多租户测试
- [x] 步骤 2：运行确认失败
- [x] 步骤 3：实现启动校验、mesh 租户信封、gatewayId 派生
- [x] 步骤 4：运行测试与全量 unittest 确认无回归
- [x] 步骤 5：运行 ruff/mypy

### G0 阶段 0 收口

**文件**

- 报告：`utility/.agent/plans/2026-12-25-gateway-multitenant/reviews/stage-0/{observability,bruteforce,run,impact,review-1,review-2,vm-e2e,personal-tenant}.md`
- 测试：`agent-gateway/tests/bruteforce/test_stage0_auth_migration.py`
- 提交：两仓阶段 0 改动（`git add` 明确文件列表）

**接口**

- 消费：T0-T5 的实现（`authenticate_request`、`migrate_v12`、`load_project_config`、`validate_tenant_security`）
- 产出：阶段门禁证据、修复提交、两仓 commit/push

**验收**

- [x] 可观测性验收（事件/指标/status 输出与脱敏扫描）、暴力测试、实跑、VM `utility-env` 隔离 E2E 通过并留证
- [x] `project_impact` 影响点检查报告覆盖 T1-T5 改动符号；两次独立 Review 阻断/应修项全部关闭
- [x] 定向与全量门禁退出码 0；按明确文件列表提交并推送两仓改动，工作区干净

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t . && .venv/bin/agent-gateway --check-contracts && .venv/bin/agent-gateway --check-config-schema && python3 scripts/check_overfitting.py`；utility `swift build && bash scripts/run-tests.sh`
- 期望：退出码 0；`reviews/stage-0/` 8 份证据齐全

**依赖 / 规模**：T5 / M

- [x] 步骤 1：执行阶段可观测性验收与脱敏扫描并落盘
- [x] 步骤 2：运行阶段 0 暴力测试（畸形 JWT/JWKS、scope 注入、迁移破坏、项目配置攻击）并修复
- [x] 步骤 3：真实启动角色进程 + mock JWKS 实跑两租户/本地模式并落盘
- [x] 步骤 4：对改动符号执行 `project_impact` 并落盘影响点报告
- [x] 步骤 5：在 VM `utility-env` 复跑阶段 0 隔离场景并清理环境
- [x] 步骤 6：个人 local 只读 smoke 与租户 mock 实测并落盘，确认不影响个人正常使用
- [x] 步骤 7：独立 Review 1 → 修复 → 复核，落盘 `review-1.md`
- [x] 步骤 8：独立 Review 2 → 修复 → 复核，落盘 `review-2.md`
- [x] 步骤 9：按明确文件列表提交并推送两仓改动，记录提交哈希与 `git status --short`

### 检查点 A（T0-T5、G0）

- [x] JWT 正反用例与默认安全通过；非回环无有效 JWT 拒绝启动；local 模式回归通过
- [x] v12 迁移在 v11 备份库演练成功、可续跑、旧数据归个人 scope；项目配置 loader 与旧字段兼容读取通过

## 阶段 1：多用户与数据面（T6-T11）

- [x] T6 请求上下文多用户扩展与 IPC/worker 传递（依赖：T2,T4，规模：M）
- [x] T7 Scope 解析、层级与 ScopeFilter 注入（依赖：T2,T6，规模：M）
- [x] T8 记忆数据面 scope 化（依赖：T7，规模：M）
- [x] T9 检索臂、图工具与按 id 操作的 scope 化（依赖：T7,T8，规模：M）
- [x] T10 多用户画像：self 锚点、实体、别名、锚点摘要（依赖：T8,T9，规模：M）
- [x] T11 cold 层 scope（依赖：T8,T9，规模：M）
- [x] G1 阶段 1 收口：可观测性/暴力测试/实跑/影响点/两次 Review/VM E2E/实测/提交推送（依赖：T10,T11，规模：M）

### T6 请求上下文多用户扩展与 IPC/worker 传递

**文件**

- 修改：`agent-gateway/src/agent_gateway/core/tenant.py:116-269`、`services/ipc/protocol.py:72-97,134-155,186-215`、`services/ipc/server.py:196-220`、`services/memory/worker.py:106-248`、`services/edge/worker_client.py:44-59`、`services/mcp/server_anchor_tools.py:31-43,109-119`、`services/mcp/server_recall_tools.py:169-180,526-527`、`services/mcp/server_memory_graph.py:56,67`、`services/mcp/server_memory.py:99`
- 测试：`agent-gateway/tests/test_tenant_multi_user.py`、`tests/test_ipc_scope.py`

**接口**

- `RequestContext` 增加 `principal: Principal | None`、`scope: ScopeRef | None`
- `MembershipResolver`（替代 `StaticTenantResolver` 的单用户假设）：`resolve(request) -> TenantContext` 校验 tenant/root、允许同租户任意声明成员；租户成员表来自租户配置 `members`（`agent-gateway.yaml` 或 JWT claims，按模式）
- IPC 信封 `RpcRequest.tenant` 扩展为 `{tenant_id, user_id, root, principal, scope}`；`IpcServer._validate_tenant` 强校验 tenant/root/user/scope，缺省或空值拒绝（`tenant_invalid`），不再跳过空 user 比较
- `MemoryWorker` 保持每租户一个 runtime，按请求上下文绑定 `bind_tenant_context` + scope contextvar；移除工具 handler 的 `TenantContext.default_local()`
- `agent_id` 来源：JWT 模式取 claims；local 模式保留入参标签但记录 `agent_id_unverified`

**验收**

- [x] 同租户两个用户（不同 JWT sub）请求都被接受并进入各自上下文；跨租户/错 root/空 user 均拒绝
- [x] IPC 信封缺 principal/scope 时拒绝；worker 内 `current_tenant_context()`/scope 始终为请求主体；不再回退 `default_local()`
- [x] agent_id 在 JWT 模式下由 claims 决定，伪造入参不生效

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_tenant_multi_user tests.test_ipc_scope`
- 期望：测试 PASS

**依赖 / 规模**：T2,T4 / M

- [x] 步骤 1：写多用户 resolver、IPC 严格校验、worker 上下文隔离测试
- [x] 步骤 2：运行确认失败
- [x] 步骤 3：实现 RequestContext/Principal 传递、MembershipResolver、IPC/worker 改动
- [x] 步骤 4：运行测试与全量 unittest 确认无回归
- [x] 步骤 5：运行 ruff/mypy

### T7 Scope 解析、层级与 ScopeFilter 注入

**文件**

- 新建：`agent-gateway/src/agent_gateway/core/scope.py`
- 修改：`agent-gateway/src/agent_gateway/services/retrieval/pipeline.py:710-722`、`services/memory/service.py`（上下文解析辅助）
- 测试：`agent-gateway/tests/test_scope_resolver.py`

**接口**

- 产出：`ScopeNode(scope_id, tenant_id, scope_type, parent_scope_id, owner_user_id, name)`
- 产出：`resolve_scope(principal: Principal, active_scope_id: str | None, connection) -> ScopeRef`；`readable_scopes(principal, connection) -> frozenset[str]`：JWT `scope_ids` 与租户 scopes 交集，并包含其授权下级（或按配置方向）；缺少个人 scope 时自动创建 `personal:<user_id>`；active 不在可读集抛 `ScopeError("scope_invalid")`
- 产出：`scope_filter_for(principal, mode: str, connection) -> ScopeFilter`：`personal` → {personal}；`authorized` → readable_scopes；`global` → {tenant_public:<tenant_id>}（仅公共层，且若 JWT 未授权 public 则拒绝）
- `pipeline.py` 入口统一接收 `scope_filter`，不依赖各 arm 自行决定

**验收**

- [x] scope 层级父子可配置（任意 scope_type），可解析多级链；未知/他租户 scope 拒绝
- [x] 三种模式的 `ScopeFilter` 结果符合定义；项目声明的 `retrievalMode` 不得超过 JWT 授权范围（取交集，未授权则拒绝）
- [x] 缺 active scope 且无默认时不静默回退，返回 `scope_invalid`

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_scope_resolver`
- 期望：测试 PASS

**依赖 / 规模**：T2,T6 / M

- [x] 步骤 1：写层级解析、三模式、越权拒绝测试
- [x] 步骤 2：运行确认失败
- [x] 步骤 3：实现 `core/scope.py` 与 pipeline 注入
- [x] 步骤 4：运行测试确认通过
- [x] 步骤 5：运行 ruff/mypy

### T8 记忆数据面 scope 化

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/memory/hot.py:534-591,599-655,1045-1051,1600-1637,1684-1763`、`services/memory/projection.py:40-113,288-417,420-518,699-845,883-932,1119-1229,1266-1345`、`services/memory/sync_store.py:26-119,134-148`、`services/memory/lifecycle.py:64-87,110-174,224-401`、`services/memory/archive.py:65-86,328-358,545-552,663-668,787-795`、`services/memory/service.py:330-446,1282-1287,1809-1864`、`scripts/reconcile_memory_projection.py:120-186`
- 测试：`agent-gateway/tests/test_memory_scope_isolation.py`

**接口**

- `add`/`search`/`get_all`/`delete`/写元数据强制 `ScopeRef`/`ScopeFilter`；hot payload 与图节点写 `owner_scope_id`、`visibility_scope_id`、`scope_id`
- outbox/tombstone/scan/orphan 表增加 `scope_id`；`memory_projection_orphans` 主键改 `(scope_id, layer, source_id)`；`drain_queue` 按 job.scope_id 恢复上下文
- `classify_tiers/purge_expired/apply_decay_v3` 接收 `scope_filter`；`tool_forget` 校验目标节点 `owner_scope_id` 属于调用者可写 scope
- 快照 manifest 新字段 `tenant_id/scope_ids`；导出按 scope filter；恢复校验 scope 归属

**验收**

- [x] 两个用户各自写入、检索、归档、忘记、清理互不可见/不可改；按 id 读取他用户节点返回 `not_found`
- [x] outbox 投影按 job.scope_id 恢复上下文；孤儿清理不跨 scope 误删
- [x] 快照导出仅含目标 scope（租户整库快照标记 `scope_ids=all` 且需管理员权限）

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_memory_scope_isolation`
- 期望：测试 PASS

**依赖 / 规模**：T7 / M

- [x] 步骤 1：写两用户 × hot/投影/outbox/归档/生命周期/快照隔离测试
- [x] 步骤 2：运行确认失败
- [x] 步骤 3：实现 hot/投影/outbox/lifecycle/archive/service/快照 scope 化
- [x] 步骤 4：运行测试与全量 unittest
- [x] 步骤 5：运行 ruff/mypy

### T9 检索臂、图工具与按 id 操作的 scope 化

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/retrieval/arms/recall.py:212-323,378-451,691-807,878-1006`、`arms/lexical.py:26-29,125-300`、`arms/semantic.py:45-111`、`arms/associative.py:81-87,121-318`、`services/memory/graph.py:114-286`、`services/memory/service.py:893-1086,1518-1582`、`services/retrieval/autocalibrate.py:100-212`、`services/retrieval/rebuild.py:36-68`、`core/memory_lifecycle.py:37-58`
- 测试：`agent-gateway/tests/test_retrieval_scope_isolation.py`

**接口**

- 各 arm 构造接收 `scope_filter: ScopeFilter`；所有 Qdrant/SQLite 查询带 scope 条件；`_DOC_CACHE` 键加 `(tenant_id, root, readable_scopes, statuses, layers)`
- `visible_to(owner_agent_id, owner_scope_id, reader, scope_filter) -> bool`：JWT 模式下 reader 来自 Principal 不能伪造；跨 scope 需显式授权
- `tool_memory_get/expand/graph/forget/status/set_processed` 先校验 scope 属主/写权限
- episode 扩展与边扩展沿 scope 过滤

**验收**

- [x] 同租户两用户召回结果不串；冷层、lexical、semantic、associative、episode/边扩展均只返回可读 scope
- [x] 按 node id 越权读取/删除/改状态被拒绝且无副作用
- [x] `visible_to` 的 `user-only`/`agent-specific` 语义在 JWT 模式下按 Principal 生效

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_retrieval_scope_isolation`
- 期望：测试 PASS

**依赖 / 规模**：T7,T8 / M

- [x] 步骤 1：写跨用户召回/扩展/越权 id 测试
- [x] 步骤 2：运行确认失败
- [x] 步骤 3：改造各 arm、图工具、service 工具、autocalibrate/rebuild 与 `visible_to`
- [x] 步骤 4：运行测试与全量 unittest
- [x] 步骤 5：运行 ruff/mypy

### T10 多用户画像：self 锚点、实体、别名、锚点摘要

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/memory/anchors.py:181-279,420-527,556-599,790-798,862-1017`、`anchor_facts.py:16-187`、`anchor_relations.py:17-198`、`entities.py:128-230`、`entity_merge.py:185-214,243-292,501-628,857-915`、`anchor_summary_store.py:309-355,575-590`、`anchor_summary_refresh.py:28-39,61-90,354-395`、`anchor_summary_generate.py:47`、`anchor_rejudge.py:406-411,523-557`、`anchor_recall.py:35-58`、`self_migration.py:168-323`
- 测试：`agent-gateway/tests/test_profile_multi_user.py`

**接口**

- 产出：`self_entity_id(scope_id: str) -> str`（uuid5(scope_id, "self")），不再使用单一 `SELF_ENTITY_ID`
- `ensure_default_anchors(connection, scope: ScopeRef) -> str` 写 per-scope self 锚点与 per-scope 别名；`anchors` 主键 `(entity_id, scope_id)`
- `anchor_profile(connection, anchor_id, scope_filter)`、`list_anchors(connection, scope_filter)`、`resolve_anchors(..., scope_filter)`、`related_anchor_profiles(..., scope_filter)` 均过滤可读 scope
- `entities.name` 唯一约束 `(scope_id, name)`；`find_exact_entity`/`semantic_candidates`/`merge_entities` 限同 scope；跨 scope 只写 `entity_merge_proposals`（审计表）不自动合并
- `anchor_summaries` 键 `(anchor_id, scope_id, lang)`；刷新/rejudge 队列键含 scope

**验收**

- [x] 两用户在各自 scope 都有独立 self 锚点，A 的事实/画像/相关画像不出现在 B
- [x] 同名实体不跨用户合并；跨 scope 只产生提案；别名按 scope 解析
- [x] 锚点摘要按 scope 生成/刷新/重判，不互相覆盖；`tool_anchor_list` 只返回可读 scope

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_profile_multi_user`
- 期望：测试 PASS

**依赖 / 规模**：T8,T9 / M

- [x] 步骤 1：写双用户 self/实体/别名/合并/摘要测试
- [x] 步骤 2：运行确认失败
- [x] 步骤 3：实现 per-scope self、实体/别名约束、合并隔离、摘要 scope 化
- [x] 步骤 4：运行测试与全量 unittest
- [x] 步骤 5：运行 ruff/mypy

### T11 cold 层 scope

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/retrieval/arms/recall.py:378-451,977-1006`、`services/memory/service.py:1263-1368,1832-1837`、`services/memory/store.py:338-354`、`services/memory/archive.py:328-358,545-552,787-795`、`services/memory/hot.py:1684-1763`、`services/retrieval/autocalibrate.py:175-212`、`services/memory/projection.py:914-926`
- 测试：`agent-gateway/tests/test_cold_scope_isolation.py`

**接口**

- `cold_point_id(scope_id: str, source_file: str, content: str) -> str`（纳入 scope）
- cold payload 增加 `tenant_id/scope_id/owner_user_id/visibility`；`memory_add_knowledge` 接收 ScopeRef；迁移脚本回填旧点 scope（按 `user_id`→个人 scope）
- cold 检索/扩展/归档扫描/自动校准/投影扫描/矛盾检测全部带 `ScopeFilter`
- 旧点 ID 重建：迁移生成映射或重建索引，按 scope 重写 payload

**验收**

- [x] 两用户相同 `source_file + content` 写入得到不同 point，不覆盖
- [x] 两用户 cold 召回/归档/校准/投影/矛盾检测互不可见
- [x] 旧 cold 点（无 scope）迁移后按 user_id 归属默认个人 scope，无 scope 缺失查询

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_cold_scope_isolation`
- 期望：测试 PASS

**依赖 / 规模**：T8,T9 / M

- [x] 步骤 1：写 cold 覆盖、召回、归档、校准、矛盾检测跨用户测试
- [x] 步骤 2：运行确认失败
- [x] 步骤 3：实现 cold point id、payload、所有 cold 路径过滤与迁移回填
- [x] 步骤 4：运行测试与全量 unittest
- [x] 步骤 5：运行 ruff/mypy

### G1 阶段 1 收口

**文件**

- 报告：`utility/.agent/plans/2026-12-25-gateway-multitenant/reviews/stage-1/{observability,bruteforce,run,impact,review-1,review-2,vm-e2e,personal-tenant}.md`
- 测试：`agent-gateway/tests/bruteforce/test_stage1_scope_isolation.py`
- 提交：两仓阶段 1 改动（`git add` 明确文件列表）

**接口**

- 消费：T6-T11 的 scope 隔离实现与 `test_multitenant_scope_matrix` 基础矩阵
- 产出：阶段门禁证据、修复提交、两仓 commit/push

**验收**

- [x] 可观测性验收、随机越权矩阵与并发暴力测试、实跑双用户/双租户服务、VM `utility-env` 隔离 E2E 通过并留证
- [x] `project_impact` 影响点报告覆盖 T6-T11 改动符号；两次独立 Review 阻断/应修项全部关闭
- [x] 定向与全量门禁退出码 0；按明确文件列表提交并推送两仓改动，工作区干净

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t . && .venv/bin/agent-gateway --check-contracts && python3 scripts/check_overfitting.py`；utility `swift build && bash scripts/run-tests.sh`
- 期望：退出码 0；`reviews/stage-1/` 8 份证据齐全

**依赖 / 规模**：T10,T11 / M

- [x] 步骤 1：执行阶段可观测性验收与脱敏扫描并落盘
- [x] 步骤 2：运行阶段 1 暴力测试（随机越权矩阵、并发竞态、越权 id、payload 上限）并修复
- [x] 步骤 3：真实启动双用户/双租户服务实跑读写/召回/画像/cold 并落盘
- [x] 步骤 4：对改动符号执行 `project_impact` 并落盘影响点报告
- [x] 步骤 5：在 VM `utility-env` 复跑阶段 1 隔离场景并清理环境
- [x] 步骤 6：个人 local 单用户回归 smoke 与租户实测并落盘，确认不影响个人正常使用
- [x] 步骤 7：独立 Review 1 → 修复 → 复核，落盘 `review-1.md`
- [x] 步骤 8：独立 Review 2 → 修复 → 复核，落盘 `review-2.md`
- [x] 步骤 9：按明确文件列表提交并推送两仓改动，记录提交哈希与 `git status --short`

### 检查点 B（T6-T11、G1）

- [x] 同租户两用户全链路隔离矩阵通过：读写/召回/扩展/画像/实体/cold/归档/快照
- [x] 本地单用户回归、现有单元测试全绿，无 `default_local()` 绕过新路径

## 阶段 2：分层与运行面（T12-T16）

- [ ] T12 分层沉淀、规则沉淀与 promotion 流程（依赖：T9,T10，规模：M）
- [ ] T13 分层神经网：networks、构建、传播、重放、强化（依赖：T8，规模：M）
- [ ] T14 进程级状态与缓存隔离（依赖：T6，规模：M）
- [ ] T15 token-proxy 多用户/多租户与 usage 查询（依赖：T4,T6，规模：M）
- [ ] T16 检索三模式（依赖：T7,T9，规模：M）
- [ ] G2 阶段 2 收口：可观测性/暴力测试/实跑/影响点/两次 Review/VM E2E/实测/提交推送（依赖：T12,T13,T14,T15,T16，规模：M）

### T12 分层沉淀、规则沉淀与 promotion 流程

**文件**

- 新建：`agent-gateway/src/agent_gateway/services/memory/promotion.py`
- 修改：`agent-gateway/src/agent_gateway/services/memory/consolidate.py:140-282,285-394,423-489,592-708,761-866,1002-1073`、`services/summarize/summary_rules.py:40-61,263-380`、`services/summarize/constants.py:23-40`、`services/summarize/summary_llm.py:30-31`、`services/memory/anchor_summary_refresh.py`
- 测试：`agent-gateway/tests/test_consolidation_scope.py`

**接口**

- `run_daily(scope: ScopeRef, ...)`、`run_weekly(scope: ScopeRef, ...)`、`compress_clusters(scope_filter, target_scope)`、`merge_summaries(...)`、`detect_contradictions(scope_filter)`；`_supersede_older` 仅同 scope 生效
- 产出：`promote_memories(source_scope: ScopeRef, target_scope: ScopeRef, memory_ids: list[str], actor: Principal) -> PromoteResult`；写目标 scope 节点/摘要 + `cross_scope` 边 + 审计记录；权限不足抛 `scope_invalid`/`promotion_denied`
- 规则沉淀层级：`summary_rules` 的层级由配置（`memory.scopes`/租户配置）驱动，解析顺序 `system/global → tenant → department → project → user`，产出带来源 scope 与版本
- `consolidate` 采样不再把 `visibility=all` 当作共享依据；仅取目标 scope 可见节点

**验收**

- [ ] 两用户沉淀互不串，摘要/折叠/矛盾检测/规则文件写入各自 scope；跨 scope supersede 被拒绝并记录
- [ ] promotion 从个人→部门/公共只在显式调用且 actor 有目标 scope 写权限时成功，生成可追溯来源与 cross_scope 边
- [ ] 规则沉淀可按可配置层级生成与解析，不硬编码层级名称

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_consolidation_scope`
- 期望：测试 PASS

**依赖 / 规模**：T9,T10 / M

- [ ] 步骤 1：写两用户沉淀、跨 scope supersede、promotion、规则分层测试
- [ ] 步骤 2：运行确认失败
- [ ] 步骤 3：实现 scope 化沉淀、promotion 模块、规则层级配置化
- [ ] 步骤 4：运行测试与全量 unittest
- [ ] 步骤 5：运行 ruff/mypy

### T13 分层神经网

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/memory/network_build.py:87-197,200-246,249-346,372-454,546-659,993-1137`、`network.py:99-231,440-563,721-773`、`attractor.py:17-40,50-203`、`replay.py:70-102,158-171,174-293`、`strength.py:82-121,124-183,254-316,319-386`、`buffer.py:66-132`
- 测试：`agent-gateway/tests/test_network_layers.py`

**接口**

- `networks` 表（见 T2）；`NetworkScope(tenant_id, network_id, scope_id, parent_network_id, kind)`
- `migrate_network(connection, network_scope, cursor=None, limit=200)`：仅该 network/scope 内按 episode/solo 分组；`build_synapse_candidates`/`group_centroids` 带 network/scope 过滤与游标续跑
- `synapses(network_id, scope_id, cross_scope)`；跨层边只由 promotion 生成（`promote_network_edge`）
- `attractor.activate(network_scope, seeds, ...)` 仅在本 network 传播，跨层沿授权 cross_scope 边且限方向/衰减；`replay` 采样与预算按 network；`strength` 衰减/强化按 network；`activation_buffer` 带 network/scope
- 语义：parent network 的神经元可引用子 network（部门网络以个人/下级为神经元，企业网络以部门为神经元），层级由 `parent_network_id` 配置可任意嵌套

**验收**

- [ ] 两个 network/scope 各自建网、建边、传播、重放、预算互不影响；跨 scope 不自动连边
- [ ] promotion 生成 cross_scope 边并记录来源；无权限 promotion 被拒绝
- [ ] 现有单用户 local 模式的网络行为回归通过；建边分批续跑不丢候选

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_network_layers`
- 期望：测试 PASS

**依赖 / 规模**：T8 / M

- [ ] 步骤 1：写分层网络构建、传播、重放、跨 scope 隔离与 promotion 测试
- [ ] 步骤 2：运行确认失败
- [ ] 步骤 3：实现 network_scope、按层构建/传播/重放/强化与跨层边
- [ ] 步骤 4：运行测试与全量 unittest
- [ ] 步骤 5：运行 ruff/mypy

### T14 进程级状态与缓存隔离

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/retrieval/trace.py:27-102`、`core/synonyms.py:21-49`、`core/embedder.py:79-149,285-321`、`services/retrieval/rerank.py:26-32,51-55,104-125`、`services/quality/config.py:189-213`、`services/quality/service.py:44-47,91-138,250-285`、`core/prompt_loader.py:87-201`、`services/retrieval/arms/recall.py:508-543`、`services/memory/graph_index.py:263-280`、`services/memory/attractor.py:17-40`、`services/memory/anchor_embeddings.py:20-22`
- 测试：`agent-gateway/tests/test_process_state_isolation.py`

**接口**

- trace 目录改为 `<tenant_root>/trace/<role>/`，`_ring` 与统计接口按 `(tenant_id, scope_id)` 过滤；`retrieval_stats` 仅返回调用者可读 scope 聚合
- 同义词按 `(tenant_id, path, mtime)` 缓存；embedder 模型实例可共享，query 缓存键加 `(tenant_id, scope_id)`；reranker 模型共享、请求状态按 scope；graph_index/anchor_embeddings/attractor 缓存键加 scope
- quality DB 路径命名租户用 `root/cache/quality.sqlite`（local 保留现有路径但记录 tenant/scope 列）；events 表加 `tenant_id/user_id/scope_id` 并按主体过滤 stats
- prompt cache 键加 `(tenant_id, root, feature, lang, scope)`；notes 目录按 scope 分目录（`root/notes/scopes/<scope_id>/`，旧 `root/notes` 迁移/映射到默认个人 scope）
- 淘汰策略：每 `(tenant, scope)` 128 条 LRU

**验收**

- [ ] 两个租户/两用户并发下 trace、同义词、embedder query 缓存、reranker、quality 统计、prompt 缓存、notes 结果互不命中/互不可见
- [ ] `retrieval_stats` 与 quality stats 只返回授权 scope；日志/指标含租户与 scope 标识
- [ ] 每 scope 缓存上限 128，超限 LRU 淘汰且不跨 scope

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_process_state_isolation`
- 期望：测试 PASS

**依赖 / 规模**：T6 / M

- [ ] 步骤 1：写跨租户/跨用户缓存与统计隔离测试
- [ ] 步骤 2：运行确认失败
- [ ] 步骤 3：实现各状态键/目录/查询的租户与 scope 隔离
- [ ] 步骤 4：运行测试与全量 unittest
- [ ] 步骤 5：运行 ruff/mypy

### T15 token-proxy 多用户/多租户与 usage 查询

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/proxy/token_proxy.py:55-204`、`proxy_models.py:114-137,164-206,211-260`、`usage_record.py:41-192`、`usage_db.py:25-90,214-215,283-301`、`cli/minod.py:23-100,351-370`、`cli/env_builder.py:47-72,135-190`
- 测试：`agent-gateway/tests/test_proxy_multiuser.py`

**接口**

- `token_proxy` 在 `auth.mode=jwt` 时逐请求验签并绑定 Principal/ScopeRef；`local` 模式保持现有单租户单用户行为
- 多租户：读取 `GATEWAY_TENANTS` 或按 JWT tenant 解析租户配置/provider；同一进程按租户隔离 usage DB 与 provider 配置
- `record_usage` 写 `tenant_id/user_id/scope_id/agent_id`；usage 查询端点（summary/tools/layers）按当前 Principal 可读 scope 过滤，移除 `TenantContext.default_local()`
- `minod`/`env_builder` 命名租户不把空 `user_id` 隐式改成 tenant_id，缺用户时拒绝启动/请求

**验收**

- [ ] JWT 模式下两用户经同一 proxy 请求，usage 归属各自 user/scope，查询互不可见
- [ ] 多租户 JWT 请求路由到各自租户 provider 与 usage DB，跨租户拒绝
- [ ] local 模式代理行为回归通过；入站无有效身份在 jwt 模式返回 401

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_proxy_multiuser`
- 期望：测试 PASS

**依赖 / 规模**：T4,T6 / M

- [ ] 步骤 1：写 proxy 多用户/多租户/usage 查询隔离测试
- [ ] 步骤 2：运行确认失败
- [ ] 步骤 3：实现逐请求 JWT、多租户路由、usage 主体过滤与 `default_local()` 移除
- [ ] 步骤 4：运行测试与全量 unittest
- [ ] 步骤 5：运行 ruff/mypy

### T16 检索三模式

**文件**

- 修改：`agent-gateway/src/agent_gateway/core/scope.py`（模式映射，T7 已建入口）、`services/retrieval/pipeline.py`、`services/memory/service.py`（recall 入口）、`core/config.py`（`retrieval.mode`）
- 测试：`agent-gateway/tests/test_retrieval_modes.py`

**接口**

- `resolve_retrieval_mode(requested: str, principal: Principal, project_config: ProjectConfig | None) -> ScopeFilter`：`personal`=当前用户个人 scope；`authorized`=JWT 授权 scopes；`global`=租户公共层 `tenant_public:<tenant_id>`；请求/项目声明的模式不可超出 JWT 授权（取交集，空则 `scope_invalid`）
- 召回响应增加 additive 字段 `scope_id`、`scope_mode`；`truncated`/`remaining` 与游标续取保持一致

**验收**

- [ ] 三模式返回结果分别限定在个人/授权/租户公共层；JWT 未授权 global 时 `global` 被拒绝
- [ ] 跨企业永不返回内容；项目配置声明的模式不越权
- [ ] 同调用同模式下检索结果可复现，scope 字段在响应与日志中一致

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_retrieval_modes`
- 期望：测试 PASS

**依赖 / 规模**：T7,T9 / M

- [ ] 步骤 1：写三模式与越权拒绝测试
- [ ] 步骤 2：运行确认失败
- [ ] 步骤 3：实现模式解析、pipeline 接入与契约字段
- [ ] 步骤 4：运行测试确认通过
- [ ] 步骤 5：运行 ruff/mypy 与契约检查

### G2 阶段 2 收口

**文件**

- 报告：`utility/.agent/plans/2026-12-25-gateway-multitenant/reviews/stage-2/{observability,bruteforce,run,impact,review-1,review-2,vm-e2e,personal-tenant}.md`
- 测试：`agent-gateway/tests/bruteforce/test_stage2_layers_runtime.py`
- 提交：两仓阶段 2 改动（`git add` 明确文件列表）

**接口**

- 消费：T12-T16 的分层沉淀/神经网/三模式/进程状态/proxy 实现
- 产出：阶段门禁证据、修复提交、两仓 commit/push

**验收**

- [ ] 可观测性验收、分层与串扰暴力测试、实跑 scheduler/proxy/网络任务、VM `utility-env` 隔离 E2E 通过并留证
- [ ] `project_impact` 影响点报告覆盖 T12-T16 改动符号；两次独立 Review 阻断/应修项全部关闭
- [ ] 定向与全量门禁退出码 0；按明确文件列表提交并推送两仓改动，工作区干净

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t . && .venv/bin/agent-gateway --check-contracts && python3 scripts/check_overfitting.py`；utility `swift build && bash scripts/run-tests.sh`
- 期望：退出码 0；`reviews/stage-2/` 8 份证据齐全

**依赖 / 规模**：T12,T13,T14,T15,T16 / M

- [ ] 步骤 1：执行阶段可观测性验收与脱敏扫描并落盘
- [ ] 步骤 2：运行阶段 2 暴力测试（沉淀/网络压力、跨租户缓存串扰、proxy 故障）并修复
- [ ] 步骤 3：真实启动调度/代理/记忆进程实跑分层任务与三模式并落盘
- [ ] 步骤 4：对改动符号执行 `project_impact` 并落盘影响点报告
- [ ] 步骤 5：在 VM `utility-env` 复跑阶段 2 场景并清理环境
- [ ] 步骤 6：个人 local 定时任务/代理 smoke 与租户多用户沉淀/usage 实测并落盘
- [ ] 步骤 7：独立 Review 1 → 修复 → 复核，落盘 `review-1.md`
- [ ] 步骤 8：独立 Review 2 → 修复 → 复核，落盘 `review-2.md`
- [ ] 步骤 9：按明确文件列表提交并推送两仓改动，记录提交哈希与 `git status --short`

### 检查点 C（T12-T16、G2）

- [ ] 分层沉淀/神经网/检索三模式/promotion 验收通过
- [ ] trace/quality/notes/usage/proxy/缓存无跨租户跨用户串扰

## 阶段 3：项目与客户端（T17-T20）

- [ ] T17 LLM 路由：provider profile、项目偏好与内部 target（依赖：T3，规模：M）
- [ ] T18 项目注册表与 project 路径白名单（依赖：T3,T6，规模：M）
- [ ] T19 utility 客户端适配与配置同步（依赖：T17,T18，规模：M）
- [ ] T20 跨仓契约、生成器、文档与迁移说明（依赖：T12,T13,T15,T16,T19，规模：M）
- [ ] G3 阶段 3 收口：可观测性/暴力测试/实跑/影响点/两次 Review/VM E2E/实测/提交推送（依赖：T20，规模：M）

### T17 LLM 路由：provider profile、项目偏好与内部 target

**文件**

- 修改：`agent-gateway/src/agent_gateway/llm/client.py:182-246,558-760`、`core/config.py`、`core/config_schema.py`、`services/rest/routes.py:73-98`、`services/proxy/proxy_config.py:189-207`、`services/proxy/proxy_state.py:123-150`、`services/proxy/proxy_provider.py`、`services/summarize/summary_llm.py`、`services/quality/engines.py:451-461`（仅调用处透传 profile）
- 测试：`agent-gateway/tests/test_llm_routing.py`

**接口**

- 配置键 `llm.profiles.<name>.{baseURL,model,apiFormat,apiKey,apiKeyEnv}`（`apiKeyEnv` 优先从 env 读取，凭据不入项目文件）；`llm.defaultProfile`
- 产出：`resolve_llm_target(context: TenantContext, profile: str | None = None, project: ProjectConfig | None = None) -> LLMTarget`；`default_target()` 等价于 `resolve_llm_target(context, None)`
- `/api/llm/chat` 新增可选入参 `profile`/`provider`；内部 LLM 调用可传 profile；`ProjectConfig.llm_provider_profile` 作为默认
- token-proxy `providers` 增加 `profile` 字段；请求头 `X-Gateway-Profile` 或项目配置指定 profile 优先，其次 `body.model` 匹配，最后 `providers[0]`；上游仍不透明转换与既有规则
- 解析日志 `llm_profile_resolved`（profile 名、tenant、model，不含密钥/endpoint 密钥）

**验收**

- [ ] 内部 LLM 调用按 profile/项目选择不同 endpoint/model/key；未配置 profile 时回退 `llm.*` 现有行为
- [ ] proxy 按 profile > body.model > 默认 provider 顺序路由，跨租户 provider 不可用
- [ ] 项目配置中的 `llm.providerProfile` 生效；任何日志/项目文件/响应不泄露密钥

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_llm_routing && .venv/bin/agent-gateway --check-config-schema`
- 期望：测试 PASS、schema 检查通过

**依赖 / 规模**：T3 / M

- [ ] 步骤 1：写 profile 解析、路由优先级、凭据不泄露测试
- [ ] 步骤 2：运行确认失败
- [ ] 步骤 3：实现 profiles 配置访问器、`resolve_llm_target`、REST/proxy 入参与路由
- [ ] 步骤 4：运行测试、schema 与契约检查
- [ ] 步骤 5：运行 ruff/mypy

### T18 项目注册表与 project 路径白名单

**文件**

- 新建：`agent-gateway/src/agent_gateway/core/project_registry.py`
- 修改：`agent-gateway/src/agent_gateway/services/memory/service.py:1179-1197,1244-1259`、`services/graph/tools.py:39-40`、`services/graph/refresh.py:33-50`、`core/project_paths.py`
- 测试：`agent-gateway/tests/test_project_registry.py`

**接口**

- 注册表文件：`<tenant_root>/projects.json`（或租户配置 `projects` 列表），`ProjectEntry(project_id, root, scope_id, tenant_id)`；读写经租户上下文与文件锁；不存在时拒绝登记项目
- 产出：`resolve_project_path(context: TenantContext, raw_path: str) -> ProjectEntry`：路径规范化 + `commonpath(entry.root, path)` 校验 + 真实路径（解析符号链接）仍在白名单内；未登记/越界抛 `ProjectPathDenied`
- `project_lookup`/`project_impact`/graph 工具只接受 `project_id` 或已登记路径；`refresh.py` 仅对登记项目建图；全局 `_TIMERS` 键含 tenant/project

**验收**

- [ ] 未登记绝对路径、`..` 逃逸、符号链接越界均返回 `project_path_denied`，不建图不读文件
- [ ] 登记项目正常查询/建图；跨租户项目不可见、不可访问
- [ ] 项目注册表损坏时移入废纸篓并拒绝对应请求，不崩溃

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_project_registry`
- 期望：测试 PASS

**依赖 / 规模**：T3,T6 / M

- [ ] 步骤 1：写越界/未登记/跨租户/损坏注册表测试
- [ ] 步骤 2：运行确认失败
- [ ] 步骤 3：实现注册表与路径白名单校验，接入 project/graph 工具
- [ ] 步骤 4：运行测试与全量 unittest
- [ ] 步骤 5：运行 ruff/mypy

### T19 utility 客户端适配与配置同步

**文件**

- 修改：`utility/Sources/Scanner/ScannerConfig.swift`、`utility/Sources/Workspace/WorkspaceModel.swift:36-49`、`utility/Sources/Workspace/WorkspaceDocumentController.swift`（关联项目配置）、`utility/Sources/Core/GatewayConfigWriter.swift:18-121`、`utility/Sources/Core/ConfigTypes.swift`（若暴露 auth/llm profile 配置项）、`utility/Sources/App/SettingsCatalog.swift`、`utility/Sources/Resources/default-config.yaml`、`utility/Sources/Resources/zh-Hans.json`、`en.json`
- 测试：`utility/Tests/*ProjectConfigTests.swift`（按仓内测试布局）、gateway 契约测试
- 文档：`utility/.claude/docs/architecture/config.md`、`config-settings-sync.md` 所列同步文件

**接口**

- 消费：gateway `contracts/graph-protocol.json` 中项目配置文件字段、`contracts/config.json` 新配置键
- 产出：utility 读取 `.agent-gateway/config.json` v1/v2（`graph.*` + 旧顶层字段），`ScannerConfig` 输出与 gateway 一致
- 工作区/项目关联：按 `Workspace.path` 解析项目配置并展示归属/provider 引用；凭据只存系统钥匙串/用户配置，界面不回显密钥
- 如暴露到设置面：按 `default-config.yaml`→`ConfigTypes`→`SettingsCatalog`→表单→i18n→文档 全链路同步

**验收**

- [ ] utility 与 gateway 对同一 v1/v2 项目配置文件读取结果一致（含 `languages`）
- [ ] 设置修改后生成的 `agent-gateway.yaml` 通过 `GatewayConfigSchema` 校验；契约生成检查通过
- [ ] 现有设置表单与 e2e-settings 回归通过；不新增明文凭据存储

**验证**

- 命令：在 utility 仓根执行 `swift build && bash scripts/run-tests.sh && bash scripts/e2e-settings.sh && python3 scripts/gen-contracts.py --check && python3 scripts/check-contracts.py && python3 scripts/check-overfitting.py`
- 期望：全部退出码 0

**依赖 / 规模**：T17,T18 / M

- [ ] 步骤 1：同步契约副本并运行 `gen-contracts.py` 更新生成文件
- [ ] 步骤 2：写 ScannerConfig/项目关联测试
- [ ] 步骤 3：实现 Swift 侧读取、展示与必要设置同步
- [ ] 步骤 4：运行 utility 全量验证与契约检查
- [ ] 步骤 5：运行 gateway 契约检查确认双向一致

### T20 跨仓契约、生成器、文档与迁移说明

**文件**

- 修改：`agent-gateway/contracts/{api,config,conventions,graph-protocol,runtime,data,memory,observability,env}.json`（按实际变更项）、`agent-gateway/README.md`、`README.zh.md`、`CLAUDE.md`、`docs/architecture.md`、`docs/contracts.md`、`docs/operations.md`
- 修改：`utility/Sources/Gateway/*.json`（逐字节同步）、`utility/README.md`、`README.zh.md`、`.claude/CLAUDE.md`、`AGENTS.md`、`.claude/docs/architecture/{config,contracts,project-graph,memory-brain,retrieval,panel-ui}.md`
- 文档迁移步骤：`docs/operations.md` 增加备份、迁移命令、旧版本回滚步骤

**接口**

- 消费：T1-T19 的全部新增配置键、错误码、API 字段、数据文件、观测事件
- 产出：`--export-contracts` 导出并提交；utility 契约副本逐字节同步；README 双语与文档同步

**验收**

- [ ] `.venv/bin/agent-gateway --export-contracts` 后 `--check-contracts` 退出码 0；utility 契约副本与 gateway 逐字节一致
- [ ] `contracts/observability.json` 覆盖新增事件且与源码发点一致；`contracts/data.json` 覆盖新数据文件
- [ ] 文档包含新增配置键、JWT 配置示例、项目配置 schema、迁移/回滚步骤与多租户部署说明

**验证**

- 命令：`cd ../agent-gateway && .venv/bin/agent-gateway --export-contracts && .venv/bin/agent-gateway --check-contracts && .venv/bin/agent-gateway --check-config-schema && python3 scripts/check_overfitting.py`；utility `python3 scripts/gen-contracts.py --check && python3 scripts/check-contracts.py && python3 scripts/check-doc-contracts.py`
- 期望：全部退出码 0

**依赖 / 规模**：T12,T13,T15,T16,T19 / M

- [ ] 步骤 1：导出一致契约并同步 utility 副本与生成文件
- [ ] 步骤 2：更新两仓 README/CLAUDE/docs 与迁移说明
- [ ] 步骤 3：运行两仓契约、schema、文档契约与过拟合检查
- [ ] 步骤 4：核对契约 diff 与源码一致

### G3 阶段 3 收口

**文件**

- 报告：`utility/.agent/plans/2026-12-25-gateway-multitenant/reviews/stage-3/{observability,bruteforce,run,impact,review-1,review-2,vm-e2e,personal-tenant}.md`
- 测试：`agent-gateway/tests/bruteforce/test_stage3_project_llm.py`
- 提交：两仓阶段 3 改动（`git add` 明确文件列表）

**接口**

- 消费：T17-T20 的项目配置/路径白名单/LLM profile/utility 适配实现
- 产出：阶段门禁证据、修复提交、两仓 commit/push

**验收**

- [ ] 可观测性验收、路径与配置攻击暴力测试、实跑项目工具/LLM 路由/utility、VM `utility-env` 隔离 E2E 通过并留证
- [ ] `project_impact` 影响点报告覆盖 T17-T20 改动符号；两次独立 Review 阻断/应修项全部关闭
- [ ] 定向与全量门禁退出码 0；按明确文件列表提交并推送两仓改动，工作区干净

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t . && .venv/bin/agent-gateway --check-contracts && python3 scripts/check_overfitting.py`；utility `swift build && bash scripts/run-tests.sh && bash scripts/e2e-settings.sh && python3 scripts/gen-contracts.py --check && python3 scripts/check-contracts.py`
- 期望：退出码 0；`reviews/stage-3/` 8 份证据齐全

**依赖 / 规模**：T20 / M

- [ ] 步骤 1：执行阶段可观测性验收与脱敏扫描并落盘
- [ ] 步骤 2：运行阶段 3 暴力测试（路径逃逸/符号链接/配置 fuzz/敏感键/LLM 故障）并修复
- [ ] 步骤 3：真实启动 gateway 与 utility/CLI 实跑项目配置、路径白名单与 LLM profile 并落盘
- [ ] 步骤 4：对改动符号执行 `project_impact` 并落盘影响点报告
- [ ] 步骤 5：在 VM `utility-env` 复跑阶段 3 场景并清理环境
- [ ] 步骤 6：个人本机只读 smoke（设置、项目配置、MCP、LLM 调用）与租户项目隔离实测并落盘
- [ ] 步骤 7：独立 Review 1 → 修复 → 复核，落盘 `review-1.md`
- [ ] 步骤 8：独立 Review 2 → 修复 → 复核，落盘 `review-2.md`
- [ ] 步骤 9：按明确文件列表提交并推送两仓改动，记录提交哈希与 `git status --short`

### 检查点 D（T17-T20、G3）

- [ ] 项目统一配置在 gateway 与 utility 一致读取，路径白名单生效，LLM profile 路由正确
- [ ] 两仓契约/生成器/文档/迁移说明同步通过

## 阶段 4：最终验证与全量收口（T21-T22、G4）

- [ ] T21 越权与隔离回归矩阵测试（依赖：G3，规模：M）
- [ ] T22 隔离端到端验证（依赖：T21，规模：M）
- [ ] G4 最终收口：全量暴力/VM E2E/两次最终 Review/全量门禁/状态与提交推送（依赖：T22，规模：M）

### T21 越权与隔离回归矩阵

**文件**

- 新建：`agent-gateway/tests/test_multitenant_scope_matrix.py`
- 修改：`agent-gateway/tests/test_memory_scope.py:26-84`、`scripts/e2e_dual_tenant.py:83-197`
- 新建：`agent-gateway/tests/test_project_config_escape.py`（如 T3/T18 已有可合并）

**接口**

- 消费：T1-T20 全部认证/scope/项目/LLM 接口
- 产出：矩阵测试：2 租户 × 2 用户 × personal/department/tenant_public scope × `remember/recall/expand/get/forget/status/merge/consolidate/archive/snapshot/proxy usage/quality/trace/notes/project_lookup/network`
- 断言矩阵：不可读内容永不出现；跨用户写入/删除/修改返回拒绝且无副作用；同名实体、相同 cold 内容、相同 self 自述各自独立；跨层 promotion 需权限

**验收**

- [ ] 矩阵覆盖所有列出操作，两用户/两租户断言全部通过
- [ ] 现有 `test_memory_scope.py` 的 `visible_to` 语义更新并在 JWT/Principal 下通过
- [ ] 扩展的 `e2e_dual_tenant.py` 每个租户至少两个用户，health/cross token 403/401 与同租户跨用户拒绝通过

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_multitenant_scope_matrix && PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t .`
- 期望：全部 PASS

**依赖 / 规模**：T20 / M

- [ ] 步骤 1：编写矩阵用例与夹具（合成数据、临时 root、mock JWT/JWKS）
- [ ] 步骤 2：运行确认新用例覆盖并暴露尚未修复项
- [ ] 步骤 3：修复发现的问题并补回归
- [ ] 步骤 4：运行全量 unittest 确认通过
- [ ] 步骤 5：运行 ruff/mypy/overfitting

### T22 隔离端到端验证

**文件**

- 修改：`agent-gateway/scripts/e2e_dual_tenant.py` 或新建 `agent-gateway/scripts/e2e_multitenant_scope.py`
- 新建：`agent-gateway/tests/fixtures/`（合成 v11 图库/配置 fixture，仅合成数据）
- 记录：`agent-gateway/.agent/status.md`（通过后回勾）

**接口**

- 消费：真实启动的角色进程（edge/memory-worker/scheduler-worker/token-proxy）、mock 企业网关（本地 JWKS + 签发测试 JWT）、mock LLM 上游
- 产出：临时 `HOME`/`GATEWAY_HOME`/`XDG_CONFIG_HOME`；场景：双租户互访拒绝、同租户多用户隔离、三检索模式、项目配置与路径白名单、LLM profile 路由、旧库迁移与续跑、旧版本配置读取降级、停止无残留

**验收**

- [ ] 所有场景在隔离环境通过并留存命令/日志摘要；生产配置/数据零访问
- [ ] 日志扫描无记忆正文/查询正文/JWT 原文/凭据；错误码与契约一致
- [ ] 进程停止后无端口/socket/锁残留，临时环境移入废纸篓清理

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python scripts/e2e_multitenant_scope.py --isolated`（脚本按实际参数输出 `E2E_MULTITENANT_OK`）
- 期望：退出码 0，输出通过标记与场景摘要

**依赖 / 规模**：T21 / M

- [ ] 步骤 1：准备合成 fixture 与 mock JWKS/JWT/LLM 工具
- [ ] 步骤 2：编写隔离场景脚本并运行
- [ ] 步骤 3：修复失败项后重跑同一组
- [ ] 步骤 4：清理临时环境并记录结果

### G4 最终收口

**文件**

- 报告：`utility/.agent/plans/2026-12-25-gateway-multitenant/reviews/stage-4/{observability,bruteforce,run,impact,review-1,review-2,vm-e2e,personal-tenant}.md`
- 测试：`agent-gateway/tests/bruteforce/test_stage4_soak.py`
- 修改：`agent-gateway/.agent/status.md`、`utility/.agent/status.md`、`plan.md` 检查点勾选、`tasks.md` 任务勾选
- 提交：两仓阶段 4 改动（`git add` 明确文件列表）

**接口**

- 消费：T21-T22 全量矩阵与隔离 E2E 结果，以及 T0-T20 全部实现
- 产出：最终验收证据、全量门禁记录、两仓 commit/push

**验收**

- [ ] 全阶段暴力用例回归 + 长时混合压测 + 随机故障注入通过；全量 VM `utility-env` E2E、个人长期 smoke 与租户全场景实测通过并留证
- [ ] 两次最终独立 Review 阻断/应修项全部关闭；全量 `project_impact` 影响点汇总无遗漏
- [ ] 两仓全量门禁退出码 0；检查点 A-E 全勾；按明确文件列表提交并推送两仓改动，工作区干净

**验证**

- 命令：`cd ../agent-gateway && ruff format --check src tests scripts && ruff check src tests scripts && .venv/bin/mypy && PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t . && .venv/bin/agent-gateway --check-contracts && .venv/bin/agent-gateway --check-config-schema && python3 scripts/check_overfitting.py`；utility `swift build && bash scripts/run-tests.sh && bash scripts/e2e-settings.sh && python3 scripts/gen-contracts.py --check && python3 scripts/check-contracts.py && python3 scripts/check_overfitting.py`
- 期望：全部退出码 0；`reviews/stage-4/` 8 份证据齐全

**依赖 / 规模**：T22 / M

- [ ] 步骤 1：执行最终可观测性验收与脱敏扫描并落盘
- [ ] 步骤 2：运行全量暴力测试（全阶段用例回归、长时混合压测、随机故障注入）并修复
- [ ] 步骤 3：两仓真实进程/真实 utility app 与 CLI 全链路实跑并落盘
- [ ] 步骤 4：全量改动影响点汇总 `project_impact` 并落盘
- [ ] 步骤 5：在 VM `utility-env` 复跑全量隔离场景并清理环境
- [ ] 步骤 6：个人本机长期使用 smoke（MCP/recall/remember/代理/设置/项目配置）与租户全场景实测并落盘
- [ ] 步骤 7：最终独立 Review 1 → 修复 → 复核，落盘 `review-1.md`
- [ ] 步骤 8：最终独立 Review 2 → 修复 → 复核，落盘 `review-2.md`
- [ ] 步骤 9：运行两仓全量门禁、勾选检查点与状态、按明确文件列表提交并推送，记录提交哈希与 `git status --short`

### 检查点 E（T21-T22、G4）

- [ ] 越权矩阵与隔离 E2E 通过；全量暴力与长时压测通过；两次最终 Review 关闭；全量门禁退出码 0
- [ ] G4 的 VM 全量 E2E、个人长期 smoke、租户全场景实测与提交推送全部完成
