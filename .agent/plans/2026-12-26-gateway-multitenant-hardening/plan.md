# agent-gateway 多租户隔离加固与缺口修复计划

**目标：** 修复 2026-12-26 多租户 Review 清单中的 1-9 项，并对第 10 项（桌面宿主保持本地单租户）固化边界与回归保护；一次升级到位，不保留旧权限模型、不保留双份配置、不做兼容回退。完成后：共享 scope 只读授权不能写删、管理/高消耗入口有角色或限流约束、self 锚点按用户隔离、promotion 有受控入口、项目 scope 与状态按租户生效、所有角色使用严格租户表、worker 按租户进程隔离、IPC/JWKS/观测/状态文件无跨租户串扰。

**背景：** 2026-12-26 只读核实（L1 源码证据，见 `tasks.md` 各任务）确认：
- token-proxy 仅以启动时 `tenant_from_env()` 的 base 租户做鉴权分支，local base 时跳过 JWT，`GATEWAY_TENANTS` 在该路径失效；`_tenant_loader` 吞异常且不校验整表。
- `ScopeFilter.contains` 同时服务读与删改；`_admin_denied` 仅覆盖 4 个入口，`memories_status`、snapshot export（含 `full_tenant`）/restore、LLM/summarize/quality/prompts 等无角色或限流约束。
- `self_entity_id(scope_id)` 不含用户，共享 scope 内多用户 self 实体冲突，`anchor_profile("self")` 在 readable 多 scope 时可能选中他人/共享 self。
- `promote_memories`/`promote_network_edge` 仅有内部实现与测试，无对外入口。
- `ProjectConfig.memory_scope` 与 `ProjectEntry.scope_id` 只解析/展示不消费。
- 项目 `graph.sqlite`/`config.json` 位于项目根或全局 `GATEWAY_PROJECT_DIR`，同一项目跨租户共享；`ownership.tenant` 仅在 recall 的一个分支校验。
- `StaticTenantResolver` 校验重复/重叠，但 memory/scheduler worker 与 token-proxy 未使用；`_roots_overlap` 不解析 realpath；`MembershipResolver` 未配置成员时放行任意 JWT `sub`；无成员生命周期操作入口。
- 所有租户在单一 memory/scheduler/edge 进程内；无 HTTP 限流；IPC 客户端按用户永久缓存；JWKS TTL 硬编码、允许 `http://`、proxy 在事件循环同步拉取；edge mesh token 缓存无失效；edge 状态文件只写首个租户；`/metrics` 认证失败计数与 trace 环形缓冲进程全局。
- 桌面宿主 `PythonScriptRunner.tenantEnvironment()` 只注入 `GATEWAY_TENANT_ID=local`，无 `GATEWAY_TENANTS` 入口，第 10 项与现计划一致。

## 范围映射

| Review 项 | 结论 | 对应任务 |
|---|---|---|
| 1 token-proxy 多租户鉴权锚定 base 租户 | 成立 | T10 |
| 2 共享 scope 读权限=删改权限；管理/高消耗接口无角色限制 | 成立 | T2、T3、T4 |
| 3 self 锚点共享 scope 串味 | 成立 | T5 |
| 4 promotion 无对外入口 | 成立 | T6 |
| 5 `memory.scope` 与 `projects.json` `scope_id` 死配置 | 基本成立 | T7 |
| 6 项目图/配置跨租户共用、ownership.tenant 不校验 | 成立 | T8 |
| 7 租户/用户生命周期管理缺失；worker 不校验重复租户/重叠根 | 成立 | T1、T11 |
| 8 单进程/限流/连接池/JWKS | 大部分成立 | T11、T12、T13 |
| 9 隔离加固项 | 成立/部分成立 | T1、T13 |
| 10 桌面宿主纯个人本地模式（明确不做项） | 符合现状 | T14 |

## 非目标

- 不把桌面宿主改造成多租户客户端：utility 仍只注入 `local` 租户身份，不暴露 `GATEWAY_TENANTS` UI/进程启动路径（第 10 项保持非目标，只增加防回归测试和文档）。
- 不实现企业 IdP 的登录/签发/撤销；租户表仍由部署配置 `GATEWAY_TENANTS` 声明，成员表由租户配置 `server.auth.members` 声明。本次提供严格校验、成员管理 CLI、配置热生效与进程隔离；不新增运行时租户 CRUD API。
- 不新增能力层之外的服务端/移动端代码，不引入新的数据库依赖或 Qdrant 版本。
- 不改动生产数据；迁移只在测试/隔离环境演练，实施阶段需先备份并获授权。

## 架构决定

1. **读写权限分离**
   - `Principal` 新增 `writable_scope_ids`；JWT claim 新增 `writable_scope_ids`（可与 `scope_ids` 同格式），必须为 `readable_scope_ids` 子集且同租户；缺省时只允许个人 scope（fail-closed），共享 scope 写入必须在 token 中显式授权。
   - `ScopeFilter` 增加 `writable_scope_ids`、`can_read(scope)`、`can_write(scope)`；本地 `local` principal 的可写集合等于可读集合。
   - 所有写入/删除/状态变更/归档/处理位/记忆生成路径在服务层校验目标 scope `can_write`，失败返回 `scope_forbidden`（新增错误码，MCP 工具以 `success:false`/error 字段返回，REST 403）；读路径只校验 `can_read`。
   - 管理操作统一经 `core/access.py`：`require_admin(principal)` 仅允许 `local` 或 `roles` 含 `admin`；高消耗接口经认证 + 每 `(tenant, user)` 令牌桶限流（固定默认限额，429 + `Retry-After`，测试可注入时钟/额度），不在本次新增可调配置键。
   - 管理入口清单：`POST /api/memories/archive`、`POST /api/consolidation/run`、`POST /api/retrieval/rebuild`、`POST /api/retrieval/calibrate`、`POST /api/memory/snapshot/restore`、`POST /api/memory/snapshot/export`（`scope_ids=all` 或 `full_tenant=true`）、`POST /api/prompts/reload`、promotion 写接口、维护任务；`memories_status`/forget/processed 不要求 admin，但要求目标 scope 可写。
   - 高消耗入口（认证即可但限流）：`/api/llm/chat`、`/api/summarize`、`/api/read`、`/api/quality/score`、`/api/quality/score_batch`、`/api/retrieval/diagnose`、snapshot 导出（非 full_tenant）。

2. **self 锚点按用户隔离**
   - 个人 scope 保留旧 `self_entity_id(scope_id)` 推导（personal scope 本身含用户，保持已有个人锚点与事实可读）；共享 scope 的 self 身份改为 `self_entity_id(scope_id, user_id)`（`uuid5(namespace, f"{scope_id}\0{user_id}")`），并要求调用方传当前 principal/context 的 `user_id`；无用户身份写入共享 scope self 直接拒绝。
   - 记忆 schema 升到 v13：为 `entities`/`anchors`/`entity_aliases` 增加 `owner_user_id`，重建唯一约束（entities 唯一键含 owner；aliases 唯一键含 owner），`ensure_default_anchors`/`canonical_entity_id`/`resolve_anchor_row`/`anchor_profile`/`anchor_list`/`recall_anchors`/`entities.store_*`/`hot._persist_semantics` 全部按当前用户过滤与写入；self 查询不得返回其他用户的 `role='self'` 锚点。
   - v13 迁移（启动前 `pre-v13` 备份）：个人 scope self 锚点保持不变；共享 scope 旧 self 锚点按 fact evidence 指向的记忆 owner 可判定时归并到对应用户的新实体，无法判定时降级为 `role='legacy_self'`（不再作为 self 暴露），不删除事实/记忆；记录迁移计数事件与完整性校验。
   - `anchor_profile("self")` 在 readable 多 scope 时优先当前用户 active scope self，其次当前用户 personal self；确定性返回，不跨用户回退。

3. **租户表与生命周期**
   - `validate_tenant_id` 只保留 `core/principal.py` 的严格规则（`^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$`），`core/tenant.py` 复用同一实现；`TenantContext`、`Principal`、`ScopeRef`、环境解析全部同一入口。
   - 新增 `load_tenant_contexts_strict()`：解析 `GATEWAY_TENANTS` 失败即抛错；拒绝重复 `tenant_id`、重复/嵌套 root；`_roots_overlap` 先对 root 做 `realpath` 规范化（处理已有 symlink/相对路径），再做 `commonpath`/前缀判断；所有角色（edge、memory-worker、scheduler-worker、token-proxy）启动统一使用，非法表直接退出 2。
   - `MembershipResolver` 在 JWT 模式下必须显式配置 `server.auth.members`（列表/映射/`"*"` 通配），未配置拒绝认证/启动，不再静默放行任意 `sub`；成员配置每次认证读取（配置热生效），新增 `agent-gateway tenants validate`、`agent-gateway members list/add/remove --tenant <id>` CLI（原子写租户配置、保留注释格式或 safety，记录审计日志；无配置写权限时失败）。
   - memory-worker/scheduler-worker 改为**单租户进程**：每个进程只接受一个租户上下文（拒绝多条目 `GATEWAY_TENANTS`），由新增 `TenantProcessSupervisor` 按租户拉起并独立重启，单租户初始化/崩溃不影响其他租户；edge/proxy 保持共享无状态入口，但按租户隔离配置解析、状态、缓存与失败（单租户配置错误只拒绝该租户请求，不拖垮其他租户）。
   - edge/proxy 每个租户的状态文件写入各自 tenant root 的 `runtime/`；edge 运行状态按租户文件生成与清理。

4. **配置与项目边界**
   - `ProjectConfig.memory.scope` 定义：默认 `"personal"` 关键字解析为当前 principal 的个人 scope；也可写显式 scope id（必须属于租户且 principal 可读/写才用于写路径）。带 `project_id`/`project_path` 的 recall/remember 使用该 scope 作为项目默认 active/write scope，并按 `retrievalMode` 生成读取集合；无权限返回 `scope_invalid`/`scope_forbidden`。
   - 删除 `projects.json` 的 `scope_id` 字段（gateway `ProjectEntry`、CLI 输出、契约与 utility `WorkspaceProjectRegistry` 同步移除；旧文件读入忽略该字段并在下次写入时不保留）；项目 scope 唯一来源是项目配置 `memory.scope`。
   - 项目可变状态按租户隔离：声明式 `config.json` 仍位于 `<project_root>/.agent-gateway/config.json`（项目归属声明），`graph.sqlite`、锁、日志、索引标记、刷新锁全部迁到 `<tenant_root>/projects/<project_key>/`（`project_key = sha256(canonical_root)[:16]`）；`GATEWAY_PROJECT_DIR` 仅作为相对子目录解析到租户 root，拒绝全局绝对路径共享；更新 graph tools/refresh/project_scan/indexer/contracts/备份归档清单。
   - `ownership.tenant` 强校验：命名租户下项目配置必须声明 `ownership.tenant == context.tenant_id`，缺失或不匹配在项目工具、refresh、recall/remember 项目选择、proxy profile 路由全部返回 `project_path_denied`（或新增明确错误码并登记）；local 租户允许为空。项目状态迁移为索引缓存重建，不迁移旧共享 `graph.sqlite`（旧文件保留不删除，记录日志）。

5. **entry 与运行时**
   - token-proxy：启动用严格租户表 + `StaticTenantResolver`（失败退出）；请求先由 token/`X-Tenant-Id` 解析目标租户并校验租户存在，再加载该租户 auth 配置；local 模式仅对 `local` 租户且回环来源生效，存在命名租户时未认证请求不得回退 base；移除 `_tenant_loader` 吞异常和 `MembershipResolver([subject])` 单元素校验；认证统一走共享 helper，所有路径按租户隔离 usage DB/scope 绑定。
   - JWKS：新增配置键 `server.auth.jwt.jwksTtlSeconds`（默认 300）、`jwksMaxStaleSeconds`（900）、`jwksMinRefreshSeconds`（60）、`jwksFetchTimeoutSeconds`（3）；`jwksUrl` 仅允许 `https://`，回环地址允许 `http://` 仅限测试/本地；cache key 加 `tenant_id + issuer`；edge 与 token-proxy 都把同步拉取放到线程池（不得阻塞事件循环）；认证失败计数与 JWKS 年龄按 tenant 维度存储、`/metrics` 只输出当前租户（或带 tenant 标签）。
   - edge mesh security/token 与 `MeshRuntime` 增加配置指纹（文件 stat + hash），配置变化后重建安全配置与 peer transport；不允许永久缓存旧 token。
   - 限流与连接池：`MemoryWorkerClient`/`SchedulerWorkerClient` 连接池有上限（默认 64）与空闲 TTL（默认 300s），按 `(tenant, root, user)` LRU 淘汰并关闭连接；应用退出/成员移除时清理；保留并暴露每租户 IPC 重任务槽指标。
   - trace `_ring` 按租户分片（每租户独立 ring）且 `_write_errors` 分租户；auth denied/JWKS metrics 分租户；补 Qdrant collection namespace 含 `tenant_id + root` 摘要的回归断言。

## 验收

- 权限矩阵：只读共享 scope token 对 `remember`/`forget`/`processed`/`status`/`archive` 全部失败且无数据变更；可写共享 scope 成功；非 admin 调管理入口 403；admin/local 成功；高消耗接口超限 429；`full_tenant` export 非 admin 403。
- self：同租户两用户同部门共享 scope 各自写 self 事实，`anchor_get("self")`/`anchor_list`/`recall` 只返回当前用户 self；个人旧数据在 v13 迁移后可读；迁移完整性/回滚演练通过。
- token-proxy：local base + `GATEWAY_TENANTS` 时未认证命名租户请求 401，JWT 租户正常；命名 base 缺 `server.auth.mode` 启动失败；重复/重叠租户启动失败（所有角色与 proxy）。
- 项目：同一项目在两个租户注册时，租户 B 无 `ownership.tenant=B` 被拒；有权限时各租户 graph.sqlite/锁/日志路径不同且互不可见；`memory.scope` 显式/默认/越权行为符合约定；`projects.json` 不再读写 `scope_id`。
- promotion：admin API/CLI 可晋升并写 `promotion_audit` 与 `derived_from` 边；无源读/目标写权限或跨租户被拒；审计字段完整。
- 运行时：单租户 worker 崩溃重启不影响另一租户；每租户 runtime 状态文件存在；多用户并发请求后 IPC 连接数有界并可淘汰；JWKS 刷新不阻塞事件循环；配置 token 轮换后 mesh 立即生效；两租户 `/metrics`/trace 只含本租户数据。
- 宿主：utility 测试断言不注入 `GATEWAY_TENANTS`、local 全路径回归通过；两仓全量门禁通过。

**验证命令门禁：**
- gateway：`python -m unittest discover -s tests`（全量 0 failures）、`ruff format --check`/`ruff check`、`mypy src`、`minod --check-contracts`、`--check-config-schema`、`python3 scripts/check-overfitting.py`、迁移/升级/隔离新测试。
- utility：`bash scripts/run-tests.sh`、`bash scripts/e2e-settings.sh`、`xcrun swift-format lint`、`scripts/check-contracts.py`/`gen-contracts.py --check`、`python3 scripts/check-overfitting.py`。
- 隔离 E2E：VM 内真实打包 app 个人全路径回归 + 多租户角色/进程隔离/JWT 两租户两用户端到端；生产配置/数据/进程零触碰；证据标注 L1/L2/L3。

## 检查点

- 检查点 A（T1-T4）：权限模型、管理/限流、写权限校验、严格租户表测试全绿；不改变默认 local 行为。
- 检查点 B（T5-T9）：v13 迁移演练、self 隔离、promotion、项目 scope/状态/ownership、契约同步完成。
- 检查点 C（T10-T14）：token-proxy、多租户进程监督、IPC 池、JWKS/观测/metrics/mesh、宿主边界测试通过。
- 检查点 D（T15-T16）：两仓全量门禁、Review、VM L3/隔离 E2E、文档/状态更新完成；提交推送需用户授权。

## 风险与回滚

| 风险 | 影响 | 缓解 | 回滚 |
|---|---|---|---|
| 权限模型使企业现有 token 无法写共享 scope | 高 | 新 token 明确 `writable_scope_ids`；缺省仅个人只读防护；更新文档/契约与签发示例；不改 local | 回退权限提交；保留个人 scope 兼容行为 |
| v13 迁移破坏锚点/事实 | 极高 | 启动前 `pre-v13` 备份、迁移事务/续跑/完整性校验、双库演练、无法归属的共享 self 降级不删除 | 停服务，旧库移入废纸篓后恢复备份；旧版代码可读备份库 |
| token-proxy 鉴权变更导致合法请求 401 | 高 | 与 edge 共享认证 helper、单测矩阵、多租户本地演练、错误码日志脱敏 | 回退 proxy 提交；修复配置后重启（不改数据） |
| 项目状态路径迁移导致图工具重建耗时/旧图暂不可用 | 中 | 路径按租户 root 创建、懒重建、保留旧 graph.sqlite 不删；迁移日志与冒烟 | 回退项目路径提交；旧图仍在原路径可回滚读取 |
| 进程监督引入启动/退出回归 | 高 | 单租户兼容路径保持 `minod --serve` 行为；监督器有独立测试与退出清理；宿主守护回归 | 回退监督器提交，保留单租户原启动方式 |
| 配置键/错误码变更未同步 | 中 | T15 专门跑生成器与两仓契约检查、配置同步清单 | 回退契约/配置提交并恢复生成快照 |
| 宿主多租户误入口 | 中 | T14 防回归测试；宿主只注入 local；不改桌面启动参数 | 回退 host 提交 |

## 开放问题

- 无阻塞项。租户 CRUD 仍由部署配置与外部编排负责（外部 IdP 签发 JWT 是既有架构决定）；若需要运行期租户 CRUD/控制面，单独立项。

## 批准记录

- 状态：实现与验证完成，已获用户授权并提交/推送（2026-12-26，gateway `0a0e697` / utility `2f27178`）
- 批准人：用户（`/goal`：开始，一次做完，最少两次 review，虚拟机端到端实跑验证）
- 批准时间：2026-12-26
