# agent-gateway 多租户隔离加固任务清单

总纲与设计见 [plan.md](plan.md)。仓库路径约定：命令中的 `../agent-gateway` 与相对路径以 utility 仓根为工作目录；下文的 `src/...`、`tests/...` 指 agent-gateway 仓，`Sources/...` 指 utility 仓。所有测试数据使用合成的 `tenant-a`/`tenant-b`、`user-a`/`user-b`、`dept-x` 等占位值，不使用生产配置、真实数据或凭据。

## 阶段 0：权限与租户基座（T1-T4）

- [x] T1 统一租户 ID 校验、严格租户表加载与 realpath 重叠检测（依赖：无，规模：M）
- [x] T2 读写权限模型（`writable_scope_ids` / `ScopeFilter` / 统一 access helper）（依赖：T1，规模：L）
- [x] T3 管理接口角色约束与高消耗接口限流（依赖：T2，规模：M）
- [x] T4 所有记忆写入与生命周期操作强制写权限（依赖：T2，规模：L）
- [x] G1 阶段 0 收口（依赖：T4，规模：M）

### T1 统一租户 ID 校验、严格租户表加载与 realpath 重叠检测

**文件**

- 修改：`agent-gateway/src/agent_gateway/core/tenant.py`、`core/principal.py`
- 修改：`agent-gateway/src/agent_gateway/services/edge/server.py`、`services/memory/worker.py`、`services/scheduler/worker.py`、`services/proxy/token_proxy.py`
- 新建测试：`agent-gateway/tests/test_tenant_validation.py`

**接口**

- `validate_tenant_id` 单一定义在 `core/principal.py`（严格正则 `^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$`），`core/tenant.py` 直接复用；删除另一套宽松规则。
- 新增 `load_tenant_contexts_strict() -> list[TenantContext]`：解析 `GATEWAY_TENANTS`/单租户 env；JSON/字段错误、重复 `tenant_id`、root 重复/嵌套/符号链接别名重叠均抛 `TenantError`（root 比较基于 `os.path.realpath` + `commonpath`）。
- `StaticTenantResolver` 使用 `load_tenant_contexts_strict` 的同一校验逻辑；edge、memory-worker、scheduler-worker、token-proxy 启动统一调用，失败日志 `tenant_invalid` 并退出码 2。

**验收**

- [x] 宽松 ID（含空格/冒号/超长）在 `TenantContext`、`Principal`、Scope 构造三处一致拒绝
- [x] 重复/嵌套 root、已有 symlink 指向同一 root 的表在四类角色启动时拒绝
- [x] token-proxy 不再有吞 `GATEWAY_TENANTS` 解析异常的 `except Exception: pass`

**验证**

- 命令：`python -m unittest tests.test_tenant_validation -v`
- 期望：全部通过；非法表四角色启动子进程均返回 2

**依赖 / 规模**：无 / M

- [x] 步骤 1：写失败测试覆盖 ID 差异、重复租户、嵌套/符号链接 root
- [x] 步骤 2：实现单一 validator 与严格 loader，接入四类角色
- [x] 步骤 3：跑新测试与现有 tenant/edge/proxy 测试

### T2 读写权限模型（`writable_scope_ids` / `ScopeFilter` / 统一 access helper）

**文件**

- 修改：`agent-gateway/src/agent_gateway/core/principal.py`、`core/auth.py`、`core/scope.py`
- 新建：`agent-gateway/src/agent_gateway/core/access.py`
- 修改契约生成源：`agent-gateway/src/agent_gateway/core/conventions.py`（新增 `scope_forbidden` 错误码）、`cli/contracts.py` 相关导出
- 新建测试：`agent-gateway/tests/test_scope_write_permissions.py`

**接口**

- `Principal.writable_scope_ids: tuple[str, ...]`：JWT claim `writable_scope_ids`，必须属于同租户且是 `readable_scope_ids` 子集；缺省为 `(personal_scope_id(tenant,user),)`（仅当该 scope 可读，否则拒绝）；local principal 可写=可读。
- `ScopeFilter.writable_scope_ids: tuple[str, ...]`、`can_read(scope_id)`、`can_write(scope_id)`；`scope_filter_for` 按 principal 权限生成读写集合，个人模式只保留个人可写；`active_scope_id` 不在可读集合时仍按现有规则拒绝。
- `core/access.py`：`is_admin(principal)`、`require_admin(principal)`、`require_scope_write(scope_filter, scope_id)`、`access_denied_error()`；服务层/REST 共用同一判断，禁止散落 `"admin" in principal.roles`。
- 错误码 `scope_forbidden` 登记到 conventions/错误映射，REST 403，MCP 工具返回 `{"success": False, "error": "scope_forbidden"}` 或既有 error 结构中带 `error_code`。

**验收**

- [x] JWT 带 `scope_ids=[personal,shared]` 但无 `writable_scope_ids` 时仅个人可写
- [x] JWT `writable_scope_ids` 含非 readable/他租户 scope 被拒绝（`scope_invalid`）
- [x] local principal 可读可写全部本地 scope 不变；共享 scope 只读/可写判定明确

**验证**

- 命令：`python -m unittest tests.test_scope_write_permissions tests.test_principal_scope tests.test_auth_jwt -v`
- 期望：全部通过

**依赖 / 规模**：T1 / L

- [x] 步骤 1：先写 Principal/ScopeFilter/JWT claim 失败测试
- [x] 步骤 2：实现字段解析、校验、access helper 与错误码
- [x] 步骤 3：跑现有认证/scope 测试确认 local/JWT 基座不回归

### T3 管理接口角色约束与高消耗接口限流

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/memory/service.py`、`services/rest/routes.py`、`services/edge/app.py`、`services/edge/routes.py`
- 新建：`agent-gateway/src/agent_gateway/core/rate_limit.py`
- 新建测试：`agent-gateway/tests/test_route_access_policy.py`

**接口**

- 管理入口统一调用 `require_admin(current_principal())`：`memories_archive` POST、`consolidation_run`、`retrieval_rebuild`、`retrieval_calibrate`、`memory_snapshot_restore`、`memory_snapshot_export` 当 `scope_ids=="all"` 或 `full_tenant=true`、`/api/prompts/reload`、维护任务入口；非 admin/非 local 返回 403 `unauthorized`（保持现有错误契约）并记录脱敏事件。
- `/api/retrieval/diagnose` 认证即可但纳入限流；`/api/llm/chat`、`/api/summarize`、`/api/read`、`/api/quality/score`、`/api/quality/score_batch`、非 full-tenant snapshot export 走每 `(tenant,user)` 令牌桶，超限 429 + `Retry-After`；默认限额集中在 `core/rate_limit.py`，测试可注入时钟/额度。
- 本地 `local` 回环请求保持可用（local principal 视为 admin 且限额按 local 主体计）。

**验收**

- [x] 非 admin JWT 调全部管理入口 403，零数据/存储变更
- [x] admin JWT 与 local 可执行管理入口；`full_tenant` 导出仅 admin/local
- [x] 同一用户超限 429；另一用户/租户额度独立；`/metrics` 可计限流拒绝（T13 接入租户维度）

**验证**

- 命令：`python -m unittest tests.test_route_access_policy tests.test_retrieval_scope_isolation -v`
- 期望：全部通过

**依赖 / 规模**：T2 / M

- [x] 步骤 1：写端点矩阵测试（角色 × 端点 × local/JWT）
- [x] 步骤 2：实现 access helper 接入与令牌桶
- [x] 步骤 3：回归现有 REST/MCP 权限与 snapshot 测试

### T4 所有记忆写入与生命周期操作强制写权限

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/memory/service.py`、`services/memory/hot.py`、`services/memory/store.py`、`services/memory/anchor_summaries`/`consolidation` 相关写入入口、`services/memory/worker_rpc.py`
- 新建测试：`agent-gateway/tests/test_write_scope_enforcement.py`

**接口**

- `_write_scope_ids`、`tool_remember`/`tool_remember_batch`、`_write_memory`、`tool_forget`（hot/cold）、`tool_set_memory_processed`、`memories_status`、`memories_archive` POST、冷/热归档与折叠生成路径在落库前检查目标 scope `can_write`；写入 active scope 不可写时拒绝，不回退到其他可写 scope。
- 按 id 操作（forget/status/processed/get archive）先按 readable 取行，再对行所属 owner/visibility scope 检查 `can_write`；只读可见返回 `scope_forbidden`/`not_found` 且无副作用。
- 内部维护任务（归档、折叠、投影、摘要、矛盾检查）按租户/scope 明确写上下文，禁止绕过 `ScopeFilter`；后台任务目标 scope 不可写时跳过并计数日志。

**验收**

- [x] 两用户同租户：user-a 读共享 scope 只读授权时，remember 共享/forget 共享/status/processed/archive 全部失败且库与 Qdrant 不变
- [x] 显式授权 `writable_scope_ids` 含共享 scope 后可正常写入/更新/删除
- [x] personal scope 写入回归通过；local 全路径回归通过

**验证**

- 命令：`python -m unittest tests.test_write_scope_enforcement tests.test_retrieval_scope_isolation tests.test_hot_memory -v`
- 期望：全部通过

**依赖 / 规模**：T2 / L

- [x] 步骤 1：写越权矩阵（读 shared/写 shared/写 personal/跨租户）
- [x] 步骤 2：逐写入入口接入 `can_write`/`require_scope_write`
- [x] 步骤 3：检查所有直接 `store.upsert_node`/`hot` 写入调用点无绕过并补测试

### G1 阶段 0 收口

- [x] 权限模型、管理/限流、写路径矩阵测试全绿
- [x] 本地 local 个人全路径 smoke（单测 + 本地隔离运行）无回归
- [x] 新错误码/字段契约生成与文档差异登记到 T15
- [x] 记录 `.agent/status.md`、关键决策入 `.agent/decisions.md`

## 阶段 1：锚点、promotion 与项目边界（T5-T9）

- [x] T5 self 锚点按用户隔离与 schema v13 迁移（依赖：T2、T4，规模：L）
- [x] T6 跨 scope promotion 受控对外入口（依赖：T2、T4，规模：M）
- [x] T7 项目 `memory.scope` 生效与移除 `projects.json.scope_id`（依赖：T2，规模：M）
- [x] T8 项目状态按租户隔离与 `ownership.tenant` 强校验（依赖：T1、T7，规模：L）
- [x] T9 项目/契约/文档同步（依赖：T3、T5-T8，规模：M）
- [x] G2 阶段 1 收口（依赖：T9，规模：M）

### T5 self 锚点按用户隔离与 schema v13 迁移

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/memory/anchor_facts.py`、`anchors.py`、`entities.py`、`anchor_recall.py`、`hot.py`、`service.py`、`store.py`、`projection.py`
- 新增迁移/备份：`agent-gateway/src/agent_gateway/services/memory/migrations`（或现有迁移入口）增加 v13、`pre-v13` 备份、`memory.json`/`data.json` 同步
- 新建测试：`agent-gateway/tests/test_self_anchor_isolation.py`、`tests/test_schema_v13_migration.py`

**接口**

- `self_entity_id(scope_id, user_id="")`：personal scope 保持旧推导；非 personal scope 必须传非空 `user_id` 并生成 `uuid5(namespace, f"{scope_id}\0{user_id}")`；缺 `user_id` 抛 `ScopeError`。
- `entities`/`anchors`/`entity_aliases` 增加 `owner_user_id`，重建唯一约束包含 owner；所有 self 创建、别名解析、锚点查询、facts 查询、anchor_list/anchor_recall 按当前 principal/context `user_id` 过滤；`resolve_anchor_row("self")` 只返回当前用户 self，优先 active scope 再 personal，不跨用户回退。
- 迁移：`pre-v13` 备份；个人 scope 旧 self 实体 ID 不变；共享 scope 旧 self 按 evidence 记忆所属用户可归属则重建到相应用户实体，不可归属降级 `role='legacy_self'` 且继续保留事实，记录迁移统计事件；完整性校验数量与 `anchor_worthy` 不丢。

**验收**

- [x] 两用户同租户同共享 scope 各写 self fact，user-a 的 `anchor_get("self")`/`anchor_list`/`recall` 不出现 user-b self
- [x] 共享 scope 无用户身份写入 self 被拒绝；个人旧数据迁移后可读且 ID/事实不丢
- [x] 迁移中断可续跑；备份文件存在；无法归属的共享 self 不再以 self 返回

**验证**

- 命令：`python -m unittest tests.test_self_anchor_isolation tests.test_schema_v13_migration -v`
- 期望：全部通过；临时库演练迁移前后行数与备份校验记录落盘

**依赖 / 规模**：T2、T4 / L

- [x] 步骤 1：写两用户共享/个人 self 隔离失败测试与迁移夹具
- [x] 步骤 2：实现 owner 维度与查询过滤，全部调用点传 user
- [x] 步骤 3：实现 v13 迁移、备份与续跑测试

### T6 跨 scope promotion 受控对外入口

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/memory/promotion.py`、`services/edge/routes.py`、`services/memory/worker_rpc.py`、`cli/api_contract.py`、`cli/minod.py`
- 新建测试：`agent-gateway/tests/test_promotion_api.py`

**接口**

- 新增管理权限 REST：`POST /api/memories/promote`（body：`source_scope_id`、`target_scope_id`、`memory_ids`、`reason`），返回 `PromoteResult`；`POST /api/memory/network/promote` 暴露 `promote_network_edge`（或同一路由参数区分），仅 admin/local。
- 授权：actor 可读 source（`can_read`）且可写 target（`can_write`），source/target 同租户且不同 scope；target 为 shared scope 时仍要求 admin；越权返回 `promotion_denied`；保留 `promotion_audit` 与 `derived_from` 边审计字段。
- 新增 CLI `agent-gateway memories promote --source-scope ... --target-scope ... --memory-id ... --reason ...`（调用本地/服务端同一核心，admin 本地身份）；更新 `api_contract`/工具契约。

**验收**

- [x] admin 晋升成功，`promotion_audit`、`derived_from` 边、来源/目标/actor/reason 落库
- [x] 非 admin、无 source 读/无 target 写、跨租户、同 scope、target personal 非本人全部被拒且无副作用
- [x] CLI 与 REST 行为一致，contracts 生成通过

**验证**

- 命令：`python -m unittest tests.test_promotion_api tests.test_consolidation_scope tests.test_network_layers -v`
- 期望：全部通过

**依赖 / 规模**：T2、T4 / M

- [x] 步骤 1：先写权限/审计测试
- [x] 步骤 2：实现 service 加 REST/CLI 入口与授权
- [x] 步骤 3：更新契约生成源并验证

### T7 项目 `memory.scope` 生效与移除 `projects.json.scope_id`

**文件**

- 修改：`agent-gateway/src/agent_gateway/core/project_config.py`、`core/scope.py`、`services/memory/service.py`、`core/project_registry.py`、`cli/minod.py`
- 修改：`utility/Sources/Workspace/WorkspaceProjectRegistry.swift`、相关 `Sources/Gateway/*.json` 契约生成源
- 新建测试：`agent-gateway/tests/test_project_memory_scope.py`；更新 utility 项目注册表单测

**接口**

- `ProjectConfig.memory_scope`：值为 `"personal"` 关键字时解析为当前 principal 个人 scope；显式 scope id 必须属于项目租户且主体可读（写路径要求可写）。新增 `resolve_project_memory_scope(context, principal, project_cfg, project_entry)`，recall/remember（带 `project_id`/`project_path`）使用该 scope 作为项目默认 active/write scope，recall 其余可读集合仍由 `retrievalMode` 决定。
- 删除 `ProjectEntry.scope_id` 与 `projects.json` 的 `scope_id` 读写；gateway `register_project`/`resolve_project_path`/`minod projects list` 与 utility `WorkspaceProjectRegistry` 同步移除；旧文件读到 `scope_id` 忽略且下次写入不保留。
- 项目 scope 越权/格式错误映射 `scope_invalid`/`scope_forbidden`，不静默回退默认 scope。

**验收**

- [x] 默认 `memory.scope=personal` 等价当前用户个人 scope；显式可写共享 scope 时 remember 写入该 scope 并可被同权限用户 recall
- [x] 只读/非成员/他租户 scope 被拒且无写入
- [x] gateway 与 utility 的 `projects.json` 文档/契约/测试均无 `scope_id` 字段；旧文件加载兼容忽略测试通过

**验证**

- 命令：`python -m unittest tests.test_project_memory_scope tests.test_project_registry tests.test_project_config -v`
- 期望：全部通过

**依赖 / 规模**：T2 / M

- [x] 步骤 1：写 scope 解析与权限失败测试
- [x] 步骤 2：实现 helper 并接入 recall/remember 项目选择
- [x] 步骤 3：两仓同步移除 `scope_id` 并更新测试/契约

### T8 项目状态按租户隔离与 `ownership.tenant` 强校验

**文件**

- 修改：`agent-gateway/src/agent_gateway/core/project_paths.py`、`core/project_config.py`、`core/project_registry.py`、`services/graph/tools.py`、`services/graph/refresh.py`、`services/graph/project_scan.py`、`services/graph/indexer_marker.py`、`services/graph/logging_setup.py`、`services/proxy/proxy_state.py`
- 修改：`contracts/data.json`、`cli/graph_contract*.py` 等生成源
- 新建测试：`agent-gateway/tests/test_project_tenant_isolation.py`

**接口**

- `project_state_dir(context, project_root)`：默认为 `<tenant_root>/projects/<sha256(realpath(project_root))[:16]>/`；`<project_root>/.agent-gateway/config.json` 仍为声明式项目配置（只读源）；`graph.stateDir`/`GATEWAY_PROJECT_DIR` 只允许相对路径并解析到租户 root 下，绝对路径拒绝启动/请求。
- `graph.sqlite`、refresh/indexer 锁、graph 日志、watcher 标记全部改用 `project_state_dir(context, root)`；`project_paths` 旧无 context 签名移除或仅内部报错禁止调用；contracts/归档清单同步新路径规则。
- `ownership.tenant`：命名租户上下文加载项目配置时必须非空且等于 `context.tenant_id`；不匹配/缺失在全部项目入口（graph lookup/impact/refresh、recall/remember 项目选择、proxy profile 路由、project_scan）返回 `project_path_denied`/登记的新错误码并记事件；local 租户可为空。`project_config.load_project_config` 接受 context 校验归属。
- 旧共享 `<project_root>/.agent-gateway/graph.sqlite` 不删除、不迁移（派生缓存），首次按租户路径重建并记录迁移日志。

**验收**

- [x] 同一项目在 tenant-a/tenant-b 注册时，各自 graph/锁/日志路径不同且互不可见；未声明或错误 `ownership.tenant` 被拒
- [x] local 项目（无 ownership.tenant）行为保持可用
- [x] 绝对 `GATEWAY_PROJECT_DIR` 被拒绝；相对路径落在各租户 root 内

**验证**

- 命令：`python -m unittest tests.test_project_tenant_isolation tests.test_project_config tests.test_graph_tools -v`
- 期望：全部通过

**依赖 / 规模**：T1、T7 / L

- [x] 步骤 1：写双租户同项目隔离与 ownership 失败测试
- [x] 步骤 2：改造 project_paths 并更新所有图状态调用点
- [x] 步骤 3：接入 ownership 校验到所有项目入口并更新契约

### T9 项目/契约/文档同步

**文件**

- 修改：gateway `README.md`/`README.zh.md`/`CLAUDE.md`/`docs/architecture.md`/`docs/operations.md`、契约生成源与 `contracts/*.json`
- 修改：utility `.claude/CLAUDE.md`、`AGENTS.md`、`README.md`/`README.zh.md`、`.claude/docs/architecture/*`、`Sources/Gateway/*` 生成文件
- 新建/更新测试：对应契约自检与文档一致性检查

**验收**

- [x] 新错误码、JWT `writable_scope_ids` claim、`memory.scope` 语义、`projects.json` 去 `scope_id`、项目 stateDir 规则、promotion 端点、v13 schema 描述全部进入双语文档与生成契约
- [x] `gen-contracts.py --check`、`minod --check-contracts`、`--check-config-schema`、`check-data-contract.py` 全通过
- [x] 配置同步清单（如新增 gateway 配置键）按 `.claude/rules/config-settings-sync.md` 完整同步

**验证**

- 命令：gateway `python -m agent_gateway.cli.minod --check-contracts` 与 `--check-config-schema`；utility `python3 scripts/gen-contracts.py --check && python3 scripts/check-contracts.py`
- 期望：退出码均为 0

**依赖 / 规模**：T3、T5-T8 / M

- [x] 步骤 1：更新 gateway 契约生成源并重导 contracts
- [x] 步骤 2：同步 utility 生成文件、配置表单与双语文档
- [x] 步骤 3：跑两仓契约与文档检查

### G2 阶段 1 收口

- [x] 迁移 v13 在隔离库演练成功、可续跑、pre-v13 备份校验通过
- [x] 双租户同项目隔离、promotion 权限审计、self 隔离测试全绿
- [x] 两次独立 Review（代码/安全边界）阻塞项关闭并落盘证据
- [x] 更新状态/决策记录，登记本阶段遗留仅限未完成项

## 阶段 2：入口、进程、资源与加固（T10-T14）

- [x] T10 token-proxy 多租户鉴权修复（依赖：T1、T2，规模：L）
- [x] T11 租户成员生命周期与按租户 worker 进程隔离（依赖：T1、T10，规模：XL）
- [x] T12 IPC 连接池有界回收与资源清理（依赖：T11，规模：M）
- [x] T13 JWKS、mesh、metrics、trace 与状态文件隔离加固（依赖：T1、T2，规模：L）
- [x] T14 桌面宿主本地单租户边界回归保护（依赖：T1，规模：S）
- [x] G3 阶段 2 收口（依赖：T14，规模：M）

### T10 token-proxy 多租户鉴权修复

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/proxy/token_proxy.py`、`core/auth.py`
- 新建/复用：`agent-gateway/src/agent_gateway/core/access.py` 或共享认证 helper；测试 `tests/test_proxy_multitenant_auth.py`

**接口**

- 删除 `_tenant_loader`/`_auth_mode(base)` 的 base 锚定：启动用 `StaticTenantResolver(strict_contexts)` 构建整表，校验每个命名租户 `server.auth.mode`（缺失/非法退出 2），无 `GATEWAY_TENANTS` 时保持单租户 `tenant_from_env()`。
- middleware 按请求解析租户：认证 helper 先由 bearer token 的租户 claim/明确 `X-Tenant-Id` 解析到表内上下文（header 只能作为提示，与 token 不一致拒绝），再按该租户 auth 配置校验；local 仅允许 `local` 租户且回环来源；存在命名租户时不因 base=local 跳过认证。
- 移除单元素 `MembershipResolver([subject])`；用整表 resolver 的 `validate_principal(context, principal)`；usage DB、scope 绑定、日志都使用本次解析的 subject；无主体/无上下文请求 401/400 且不写 usage。

**验收**

- [x] local base + `GATEWAY_TENANTS=[tenant-a]`：无 token 访问 tenant-a 返回 401；带 tenant-a 有效 JWT 200；tenant-b/未知租户拒绝
- [x] 命名 base 缺 `server.auth.mode` 启动退出 2；非法 `GATEWAY_TENANTS` 不再被吞
- [x] JWT/并发请求按租户隔离 usage DB 与日志 scope；本地单租户 proxy 回归通过

**验证**

- 命令：`python -m unittest tests.test_proxy_multitenant_auth tests.test_auth_jwt tests.test_token_proxy -v`
- 期望：全部通过

**依赖 / 规模**：T1、T2 / L

- [x] 步骤 1：写多租户 proxy 鉴权矩阵测试
- [x] 步骤 2：实现 resolver 注入与请求级认证/绑定
- [x] 步骤 3：跑现有 proxy 测试与本地 smoke

### T11 租户成员生命周期与按租户 worker 进程隔离

**文件**

- 修改：`agent-gateway/src/agent_gateway/core/tenant.py`（`MembershipResolver`）、`services/memory/worker.py`、`services/scheduler/worker.py`、`services/edge/app.py`、`services/edge/server.py`、`cli/minod.py`
- 新建：`agent-gateway/src/agent_gateway/services/supervisor/tenant_supervisor.py`、`tests/test_tenant_supervisor.py`、`tests/test_membership_lifecycle.py`
- 修改文档：`docs/operations.md`（多租户部署/生命周期）

**接口**

- `MembershipResolver` JWT 模式：`server.auth.members` 空/缺失时拒绝（不再放行任意 `sub`），支持显式 `["*"]` 通配；成员每次认证从配置读取，移除成员立即在下一次请求生效；成员配置非法启动/认证报错。
- CLI：`agent-gateway tenants validate`（校验租户表/root/auth 配置/成员配置）、`agent-gateway members list|add|remove --tenant <id> --user <id>`（原子写租户配置 `server.auth.members`、带备份/审计事件与失败回滚，不写凭据）。
- `MemoryWorker`/`SchedulerWorker`：只接受单租户上下文（启动时若 `GATEWAY_TENANTS` 多于 1 条 exit 2，提示由 supervisor 拉起）；socket 路径仍按租户 root 解析。
- 新增 `TenantProcessSupervisor`：按严格租户表为每个租户启动 memory-worker/scheduler-worker（可能 edge/proxy 单例），监控退出与健康、指数退避重启、单租户失败不影响其他子进程；关闭时并发终止并等待；状态按租户写 `<tenant_root>/runtime/*.json`。edge 启动校验表结构（重复/重叠）失败退出 2，但单租户 auth/配置错误只影响该租户请求（其他租户可用）。
- 旧单租户 `minod --serve` / 宿主守护保持原单进程角色行为；多租户入口由 supervisor 驱动（CLI 参数由实现确定并写入运维文档）。

**验收**

- [x] 未配置 members 的 JWT 租户认证被拒；显式成员可认证；移除成员后下一请求立即 401/403
- [x] 两租户 worker 进程 PID 不同；杀死 tenant-a memory-worker 仅 tenant-a 状态 degraded，tenant-b 正常且被重启恢复
- [x] 非法/重复/重叠租户表在 edge/worker/proxy/supervisor 启动即拒绝
- [x] `members add/remove` 写配置可校验、可回滚，操作日志无敏感信息

**验证**

- 命令：`python -m unittest tests.test_tenant_supervisor tests.test_membership_lifecycle tests.test_worker_startup -v`
- 期望：全部通过；隔离测试在临时目录运行，不触碰用户目录

**依赖 / 规模**：T1、T10 / XL

- [x] 步骤 1：写成员 fail-closed、CLI、supervisor 失败隔离测试
- [x] 步骤 2：实现严格成员校验与成员 CLI 原子写
- [x] 步骤 3：实现单租户 worker 限制与 supervisor 拉起/重启/清理
- [x] 步骤 4：更新多租户启动/生命周期文档并回归单租户宿主守护测试

### T12 IPC 连接池有界回收与资源清理

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/edge/worker_client.py`、`services/ipc/client.py`、`services/ipc/server.py`
- 新建测试：`agent-gateway/tests/test_ipc_pool_bounds.py`

**接口**

- `MemoryWorkerClient`/`SchedulerWorkerClient`：`OrderedDict` 或等价 LRU，默认上限 64 连接、空闲 TTL 300s（常量/构造参数可注入，测试可调）；`_client` 命中更新活跃时间，超限/过期异步关闭并移除；每个 key 加连接锁避免并发关闭使用中连接；`close()` 清全部并等待关闭。
- 暴露连接池统计（大小/淘汰数）供状态/指标；成员移除或租户卸载（生命周期）触发对应 key 关闭；IPC 服务端连接关闭清理任务/等待者不泄漏。
- 保留现有 `_Budget` 每租户 heavy 槽/全局并发/队列上限并补测试指标。

**验收**

- [x] 模拟 100 个用户请求后客户端连接数 ≤ 64，最旧被淘汰/关闭且无泄漏 pending 请求
- [x] 空闲超过 TTL 的连接自动关闭；正在进行的请求不被淘汰中断
- [x] 并发同用户请求复用单连接，不同用户隔离；关闭后资源可回收

**验证**

- 命令：`python -m unittest tests.test_ipc_pool_bounds tests.test_ipc -v`
- 期望：全部通过

**依赖 / 规模**：T11 / M

- [x] 步骤 1：写并发/上限/TTL 测试
- [x] 步骤 2：实现有界池与关闭清理
- [x] 步骤 3：回归 IPC 现有测试与 edge 调用

### T13 JWKS、mesh、metrics、trace 与状态文件隔离加固

**文件**

- 修改：`agent-gateway/src/agent_gateway/core/auth.py`、`core/config_schema.py`、`services/edge/app.py`、`services/edge/server.py`、`services/edge/mesh_runtime.py`、`services/mesh/transport.py`、`services/rest/routes.py`、`services/retrieval/trace.py`
- 修改：`services/proxy/token_proxy.py`（JWKS 线程池调用）
- 新建测试：`agent-gateway/tests/test_jwks_and_observability_isolation.py`、`tests/test_mesh_token_reload.py`、`tests/test_collection_namespace.py`

**接口**

- 配置键（gateway-owned）：`server.auth.jwt.jwksTtlSeconds`、`server.auth.jwt.jwksMaxStaleSeconds`、`server.auth.jwt.jwksMinRefreshSeconds`、`server.auth.jwt.jwksFetchTimeoutSeconds`，`JwksCache` 从 `load_auth_config` 注入；`jwksUrl` 只允许 `https://`（回环 `127.0.0.1`/`::1`/`localhost` 允许 `http://`）；cache key 含 tenant_id+issuer；proxy/edge 认证均在线程池执行，禁止事件循环内同步 `httpx.get`。
- mesh/security：`EdgeApplication.security_for` 缓存键加入 config 指纹（文件 stat+hash 或 loader revision），配置 token/hosts/origins 变化后重建 security/mesh app 与 `MeshRuntime` transport；peer token 变更热生效。
- 观测：`auth_denied_counts`/`jwks_age_seconds` 按 tenant 存储；`/metrics` 只输出当前认证租户（或带 tenant 标签但调用者只允许看本租户）；trace `_ring` 按 tenant 分片、`_write_errors` 分租户；Qdrant 共享 namespace 回归断言包含 tenant+root 摘要。

**验收**

- [x] 测试时钟推进下 JWKS 按配置 TTL/过期/刷新间隔生效；非回环 `http://` url 配置拒绝；Web 请求刷新 JWKS 期间事件循环仍可响应其他请求（proxy/edge 均测）
- [x] 两租户并发 `/metrics` 只含各自 tenant 的 auth denied/JWKS 指标；trace 查询不串租户且每租户 capacity 独立
- [x] mesh token 轮换后新请求用新 token 鉴权、旧 token 失效；edge 每租户 runtime 状态文件存在且清理正确
- [x] `tenant_collection_namespace` 对同 tenant 不同 root/不同 tenant 生成不同后缀

**验证**

- 命令：`python -m unittest tests.test_jwks_and_observability_isolation tests.test_mesh_token_reload tests.test_collection_namespace tests.test_auth_jwt -v`
- 期望：全部通过；配置 schema/生成契约在 T15 同步

**依赖 / 规模**：T1、T2 / L

- [x] 步骤 1：写 JWKS 轮换/非阻塞/metrics/trace/namespace 测试
- [x] 步骤 2：实现配置键与 auth 隔离、线程池化
- [x] 步骤 3：实现 mesh 指纹失效、每租户状态/观测与 trace 分片

### T14 桌面宿主本地单租户边界回归保护

**文件**

- 修改：`utility/Tests/UtilityTests/GatewayEnvironmentTests.swift`（或新增 `TenantBoundaryTests.swift`）、相关文档
- 修改：`utility/.claude/CLAUDE.md`、`AGENTS.md`、`README.md`/`README.zh.md`（如需说明多租户仅 gateway 独立部署）

**验收**

- [x] utility 测试断言 `PythonScriptRunner.tenantEnvironment()` 只注入 `GATEWAY_TENANT_ID=local`/root/user，不注入 `GATEWAY_TENANTS`；健康探测只使用 `.local()`
- [x] 本地打包/宿主流程回归（T16）确认无多租户入口；文档明确桌面宿主为本地单租户，多租户仅独立 gateway 部署

**验证**

- 命令：`swift test --filter GatewayEnvironmentTests`（或项目既有测试入口）
- 期望：全部通过

**依赖 / 规模**：T1 / S

- [x] 步骤 1：新增边界测试并确认现有 env 注入
- [x] 步骤 2：补齐文档边界说明

### G3 阶段 2 收口

- [x] token-proxy 多租户矩阵、supervisor 故障隔离、IPC 池、JWKS/metrics/trace/mesh 测试全绿
- [x] 两次独立 Review（并发/鉴权/资源）阻塞项关闭
- [x] 临时目录/VM 隔离演练通过，记录证据位置；生产零触碰

## 阶段 3：同步与全量验证（T15-T16）

- [x] T15 跨语言契约、配置与文档全量同步（依赖：T3、T5-T10、T13，规模：M）
- [x] T16 全量门禁、审查与隔离端到端验证（依赖：T15，规模：XL）
- [x] G4 最终收口（依赖：T16，规模：M）

### T15 跨语言契约、配置与文档全量同步

**文件**

- gateway：`contracts/*.json`、`src/agent_gateway/cli/*contract*.py`、`README*.md`、`CLAUDE.md`、`docs/architecture.md`、`docs/operations.md`、`docs/contracts.md`
- utility：`Sources/Gateway/*.json`、`Sources/Core/*`（仅生成/契约）、`default-config.yaml`、`SettingsCatalog`/生成 Swift（若新配置键暴露）、`README*.md`、`AGENTS.md`、`.claude/CLAUDE.md`、`.claude/docs/architecture/*`

**验收**

- [x] 新配置键（JWKS 4 项）与错误码 `scope_forbidden`、JWT claim `writable_scope_ids`、promotion 端点、project scope/state 规则、v13 schema、进程监督/成员 CLI 全部在契约与双语文档一致
- [x] utility 配置同步清单（`default-config.yaml` → `ConfigTypes` → `SettingsCatalog`/表单/i18n → README/AGENTS/CLAUDE/config.md）逐项完成或按 gateway-owned 约定登记
- [x] 两仓生成文件逐字节一致/生成器检查通过；`python3 scripts/check-overfitting.py` 两仓 0 P0

**验证**

- 命令：gateway `python -m agent_gateway.cli.minod --check-contracts`、`--check-config-schema`、`python3 scripts/check-overfitting.py`；utility `python3 scripts/gen-contracts.py --check`、`python3 scripts/check-contracts.py`、`python3 scripts/check-overfitting.py`
- 期望：退出码均为 0

**依赖 / 规模**：T3、T5-T10、T13 / M

- [x] 步骤 1：更新 gateway 契约源并重导
- [x] 步骤 2：同步 utility 生成/配置/文档
- [x] 步骤 3：两仓契约/隐私/过拟合检查

### T16 全量门禁、审查与隔离端到端验证

**文件**

- 新增/更新：gateway/utility 相关测试、`.agent/sandbox.md`/`.agent/status.md`/`.agent/lessons.md`、审查证据目录（如 `.agent/plans/2026-12-26-gateway-multitenant-hardening/reviews/`）

**验收**

- [x] gateway 全量 unittest（含新测试）、ruff format/check、mypy src 全部退出 0
- [x] utility `bash scripts/run-tests.sh`、`bash scripts/e2e-settings.sh`、`xcrun swift-format lint` 全部退出 0
- [x] VM 隔离环境 L3：真实打包 app local 全路径 smoke（记忆/检索/项目/任务/重启/退出）；多租户 JWT 两租户两用户 E2E（token-proxy 鉴权、共享只读/可写 scope、self 隔离、项目隔离、promotion、metrics/trace、worker 故障隔离、IPC 池/JWKS 轮换）
- [x] 两次独立 Review 全部阻塞项关闭；隐私扫描无真实个人信息/密钥；未触碰生产配置/数据/进程
- [x] 状态/决策/教训更新；提交与推送仅按用户授权执行

**验证**

- 命令：见 plan.md「验证命令门禁」；VM 脚本/输出记录路径写入 evidence
- 期望：所有命令退出 0，TST-07 证据分级在汇报中标注

**依赖 / 规模**：T15 / XL

- [x] 步骤 1：跑 gateway/utility 全量门禁并修复回归
- [x] 步骤 2：建一次性隔离环境（sandbox skill），执行 VM L3 与多租户 E2E
- [x] 步骤 3：两次独立 Review、关闭阻塞项、清理临时环境
- [x] 步骤 4：更新状态文档并提交推送（状态/决策/教训已更新；已获用户授权）

### G4 最终收口

- [x] 检查点 A-D 全勾；未决问题为零或明确登记
- [x] 两仓工作区干净、无验证残留、无未同步文档（实现/契约/文档均已同步并提交推送）

## 偏移记录

| 日期 | 变更与类型 | 原因 | 影响与决定 |
|---|---|---|---|
| 2026-12-26 | 初始计划；范围覆盖 Review 1-9 修复与 10 边界保护 | 用户要求写计划全部改掉 | 待批准后按阶段执行；未改业务代码 |

## 交接

- 当前位置：计划已写入，待用户批准执行。
- 下一步动作：批准后从 T1/T2 开始，先写失败测试再实现。
- 未决问题：无阻塞；租户表是否保持部署配置声明（本次按非运行期 CRUD 处理）如用户要求运行期 CRUD 控制面需追加范围。

| 2026-12-26 | T5 迁移实现落在 `services/memory/self_migration_v13.py` + `store.py` 约束升级，未新建 `migrations/` 目录 | 复用现有 store 迁移入口与启动前备份链 | 验收与测试不变，`test_schema_v13_migration` 覆盖 |
| 2026-12-26 | T9/T15 契约源与路径文档补齐：`graph-protocol.project_config.file` 改取项目声明配置、`state_dir.files` 移除 `project_config` 并补 `refresh_lock`，`observability` graph.log 路径改为租户状态目录/无项目根回退缓存 | 最终文档/契约复核发现旧路径与字段语义残留 | 两仓重导/同步与生成器断言已通过；旧项目不迁移历史说明保留 |
| 2026-12-26 | T16 VM 多租户实跑使用打包 app 同一 wheel 直启 supervisor/edge/token-proxy；本地 smoke 使用 dummy LLM | 桌面宿主按 T14 不注入 `GATEWAY_TENANTS`；避免真实模型费用 | `MT_E2E_OK`、`LOCAL_MCP_OK`；真实 LLM 摘要成功链路不在本计划验收范围 |
