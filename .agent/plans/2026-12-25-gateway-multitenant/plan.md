# agent-gateway 多租户、多用户、多 agent 接入与分层记忆总纲计划

**目标：** 让 agent-gateway 一次具备企业级多租户完全隔离、租户内多用户/多 agent 请求级身份（企业网关签名 JWT、授权外置）、可配置作用域层级下的分层神经网/沉淀/检索与独立画像，以及项目级统一 JSON 配置与 LLM 路由；每阶段以可观测性、暴力测试、实跑、影响点检查、两次独立 Review、VM 隔离 E2E、个人与租户实测和提交推送收口，不影响个人正常使用。

**背景：** 现有 `TenantContext` 一租户绑一 `user_id`，仅静态 `server.mesh.token` 鉴权（无 JWT）、租户内多用户会跨用户读写在记忆/锚点/神经网/沉淀/快照全链路，项目配置只有 graph 读取 `includes/excludes/languages`，LLM 内部调用只能走全局 `default_target()`。用户 2026-12-25 要求一次做齐，并确认：签名 JWT、授权交企业网关、项目统一 `.agent-gateway/config.json`、多企业完全隔离、分层神经网/沉淀/检索、多用户画像隔离、深入排查受影响逻辑、思考探优、总纲阶段化、每阶段两次 Review、影响点检查、VM 隔离端到端、个人与租户实测、暴力测试、实跑、允许全部调用、提交推送。

**架构：** 企业=租户（物理隔离：独立 root/collection/SQLite/usage/trace/notes/备份）；租户内引入 `Principal`（JWT claims）与可配置 `scope_nodes` 层级，所有记忆/图/锚点/摘要/神经网/沉淀/检索/投影/生命周期强制 `ScopeFilter`（fail-closed）；神经网以 `networks` 容器按层构建，跨层只经显式 promotion 边；本地 `local` 租户保留回环免鉴权，命名租户一律 JWT 验签。项目根 `<project>/.agent-gateway/config.json` 作为唯一项目级配置，声明项目归属与 provider profile 引用（不含凭据）。

**技术栈：** Python 3.12（unittest / mypy strict / ruff / aiohttp）、Qdrant、SQLite（WAL）、JWT/JWKS（PyJWT + cryptography，RS256/ES256）、Unix Domain Socket、Swift/AppKit/SwiftPM。

**计划状态：** 待批准

**依据：** 用户 2026-12-25 全部决策与收口要求；三份并行只读代码排查报告（证据见 `tasks.md` 各任务「文件」节）；旧计划 `2026-12-24-architecture-observations`（状态待批准、任务未勾选，但角色进程/TenantContext/outbox 等已落地）由本计划扩展并取代（用户 2026-12-25 确认）；现有架构基线 `agent-gateway/docs/architecture.md`、`CLAUDE.md`、`.agent/sandbox.md`。

## 完成后逻辑架构图

完成后的总体逻辑架构如下（单向向下，租户物理隔离边界内再按可配置 scope 分层）：

```mermaid
flowchart TD
    subgraph Ext[外部入口与客户端]
        IND[个人本地模式<br/>utility + agent 客户端]
        ENT[企业模式<br/>agent 客户端接入共享 gateway]
        PJ[项目根配置<br/>.agent-gateway/config.json<br/>归属 / scope / provider 引用 / graph]
        IDP[企业网关与 IdP<br/>登录鉴权 · 签发 JWT · 下发 scopes]
    end

    subgraph Edge[gateway-edge 无状态入口]
        AUTH[认证层<br/>local 回环 或 JWT/JWKS 验签<br/>产出 Principal]
        SCOPE[租户与 Scope 解析<br/>Membership / scope 树 / 项目注册表<br/>路径白名单]
        PROTO[协议入口<br/>MCP · REST · Mesh · project_lookup/impact]
    end

    subgraph IPC[内部 IPC · UDS · 租户信封]
        ENV[RequestEnvelope<br/>Principal + ScopeRef + request/trace id]
    end

    subgraph Workers[角色进程]
        MW[memory-worker<br/>租户运行时按请求绑定 scope]
        SW[scheduler-worker<br/>按租户/scope 调度与预算]
        TP[token-proxy<br/>逐请求身份 · provider profile 路由]
    end

    subgraph ScopeLayer[租户内可配置作用域层级]
        EN[企业公共层 tenant_public]
        DP[部门 / 团队 / 项目层]
        PS[个人层 personal]
        PROMO[promotion 流程<br/>跨层显式晋升 · 来源审计]
    end

    subgraph Memory[记忆与画像 · scope 过滤 fail-closed]
        MEM[hot / cold / archive 检索<br/>三模式: personal / authorized / global]
        PROF[画像与锚点<br/>per-scope self · 实体 / 别名隔离]
        CONS[沉淀 / 摘要折叠 / 规则沉淀<br/>跨层禁止 supersede]
        NET[分层神经网 networks<br/>个人事实簇 → 部门 → 企业 可嵌套]
    end

    subgraph Store[租户物理隔离 root]
        QD[(Qdrant 租户命名空间<br/>hot / cold / archive<br/>payload: tenant/scope/owner/visibility)]
        MG[(memory_graph.sqlite v12<br/>scopes · networks · anchors · 摘要)]
        SQ[(SQLite: outbox/tombstone<br/>scheduler_state · usage · quality)]
        FS[(trace / notes / prompts / snapshots)]
    end

    subgraph LLM[LLM 上游]
        LP[租户 LLM profiles<br/>个人 AI 或公司自建网关]
    end

    IND --> PJ
    ENT --> PJ
    IND --> AUTH
    ENT --> IDP
    IDP -->|签名 JWT + scopes| AUTH
    PJ -->|项目声明, 不含凭据| SCOPE
    AUTH --> SCOPE
    SCOPE --> PROTO
    PROTO --> ENV
    ENV --> MW
    ENV --> SW
    ENV --> TP
    MW --> ScopeLayer
    SW --> ScopeLayer
    ScopeLayer --> Memory
    Memory --> Store
    CONS --> Store
    MW --> CONS
    TP --> LP
    TP --> SQ
    Memory --> NET
    NET --> Store
    PROMO --> CONS
    PROMO --> NET
    AUTH -->|日志/指标| FS
    MW -->|事件/指标| FS
    TP -->|usage| SQ
```

```mermaid
flowchart TD
    A[请求到达: 客户端 + JWT + 项目上下文] --> B{auth.mode}
    B -->|local 且回环| C[本地 Principal: local 租户 + local 用户]
    B -->|jwt| D[按租户 JWKS 验签<br/>issuer/audience/exp/nbf/claims]
    D -->|失败| X1[401 invalid_token / unauthorized]
    D -->|通过| E[Principal: tenant/user/agent/roles/scopes]
    C --> E
    E --> F[Membership + scope 解析<br/>active scope 必须在可读 scopes 内]
    F -->|失败| X2[scope_invalid]
    F --> G{检索/操作模式}
    G -->|personal| H1[个人 personal scope]
    G -->|authorized| H2[JWT 授权的 scopes 集合]
    G -->|global| H3[租户公共层 tenant_public]
    H1 --> I[ScopeFilter 注入 pipeline / SQL / Qdrant payload filter]
    H2 --> I
    H3 --> I
    I --> J[写/读/投影/归档/快照/画像/神经网/沉淀<br/>结果均带 scope 归属]
    J --> K[结构化日志 + 低基数指标<br/>脱敏 · 含 tenant/scope/request/trace]
    J -->|越权| X3[cross_scope_denied / not_found]
```

## 非目标

- 不做跨企业联合查询、跨租户共享记忆或跨租户全局层；「全局」仅指本租户公共层（用户 2026-12-25 确认）。
- 不做 gateway 内多 agent 调度（用户 2026-12-25：后续再做），不做本地 RBAC/登录页/管理后台（授权交企业网关）。
- 不保留旧单进程入口、旧配置快照、旧 `.utility` 路径与兼容 shim（项目规则「架构升级一次到位」，CLAUDE.md）。
- 不改变既有 MCP 工具名称与必需入参、既有 REST 路径与 `/mesh/*` 行为；只新增身份/作用域字段、错误码与端点（契约测试锁定）。
- 不把凭据/token 写入项目级配置文件（用户要求 + `.agent/rules/privacy.md`）。
- 增强档不做 promotion 审批工作台、跨层统计报表、按 scope 快照导出 UI（不阻塞本次验收）。

## 全局约束

- 路径：gateway 改动在 `agent-gateway` 仓（`src/agent_gateway/`、`tests/`、`scripts/`、`contracts/`、`README*.md`、`CLAUDE.md`、`docs/`）；宿主改动在 `utility` 仓（`Sources/`、`Tests/`、`.claude/docs/architecture/`）。
- 依赖方向：`core/ ← services/*`；`core` 不 import `services`；`services/edge` 不 import 领域存储实现；`services/{memory,scheduler,proxy}` 不 import `services/mcp`（AST 守卫）。
- 类型边界：跨语言/未知键树统一 `ConfigValue`/`JsonValue`；禁止新增 `[String: Any]`/`JSONSerialization`；mypy strict 覆盖 `src`/`tests`/`scripts`。
- 配置：生产代码唯一经 `core.config`/`core.project_config` 解析；`core` 导入不读配置/不建客户端；新增访问器必须进 `config_schema`；`tests/test_config_reload_guard.py` 禁止导入期快照与配置值默认参数。
- 身份：命名租户请求必须经 JWT 验签；客户端自报 `x-tenant-id/x-user-id/x-agent-id` 不得作为身份依据；未带 scope 的读写 fail-closed 返回 `scope_invalid`；本地 `local` 租户回环免鉴权仅限 `server.auth.mode=local`。
- 租户隔离：`TenantContext.root` 是物理隔离边界；同 root 跨租户/跨 scope 路径拒绝；跨企业不共享 collection、SQLite、缓存、trace、notes、备份；不得在代码中出现模块级默认租户/默认用户/数据路径常量。
- 数据迁移：所有 schema 变更先 `VACUUM INTO` 备份；删除文件移入废纸篓；新增数据文件进入 `core/storage.py DATA_FILES`、`contracts/data.json` 与 utility `ArchiveScope`。
- 契约：`contracts/*.json` 由 gateway 导出，utility `Sources/Gateway/*.json` 逐字节同步，Swift 常量由 `scripts/gen-contracts.py` 的生成器产出；新增配置键/接口/错误码同批同步 README 双语、`CLAUDE.md`、`docs`、utility 配置面与 i18n。
- 可观测性：结构化 JSON 日志携带 `role/event/request_id/trace_id/tenant_id/scope_id`（`user_id` 哈希或截断），不记录记忆正文、查询正文、JWT 原文、凭据；指标低基数；每阶段新增事件必须在契约与日志扫描中可验证。
- 实跑：每阶段不得只停留在单元测试；必须真实启动角色进程与 mock 企业网关/JWKS/LLM 完成实跑，并记录命令与输出摘要。
- 暴力测试：每阶段按「暴力测试方案」执行 fuzz、并发、越权随机矩阵、故障注入与资源上限测试，失败必须修复并补回归，禁止跳过或降级。
- 每阶段收口（强制）：影响点检查（`project_impact`，取不到须声明未取得，不默认全部）→ 至少两次独立 Review（报告落盘并关闭全部阻断/应修项）→ VM `utility-env` 端到端隔离验证 → 个人（local 模式，不影响正常使用）与租户（mock 企业网关多租户/多用户）实测 → 门禁 → 提交推送。顺序与证据见「每阶段收口门禁」。
- 允许全部调用：用户 2026-12-25 授权执行本计划时允许全部必要的工具与命令调用，无需逐条确认；仍禁止触碰生产凭据/数据（个人实测仅做只读 smoke，不改生产配置/数据），禁止 force push/改写历史。
- 提交推送：用户 2026-12-25 授权。每阶段收口通过后按仓库规范分别提交并推送两仓改动：只 `git add` 明确文件列表（禁止 `git add -A`）、提交信息遵循 `类型(范围): 中文摘要`、不提交生成物以外的临时/凭据/验证数据；推送前确认工作区与远端同步。
- 验证隔离：默认使用临时 `HOME`/`GATEWAY_HOME`/`XDG_CONFIG_HOME`/Qdrant/图库、合成数据、本地 mock LLM 与 mock 企业网关 JWKS；端到端阶段必须在 VM `utility-env` 内复跑，驱动方式按 `.agent/sandbox.md` / `.agent/environment.md`；临时环境清理时移入废纸篓。
- 验证命令：gateway `ruff format --check src tests scripts`、`ruff check src tests scripts`、`.venv/bin/mypy`、`PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t .`、`.venv/bin/agent-gateway --check-contracts`、`.venv/bin/agent-gateway --check-config-schema`、`python3 scripts/check_overfitting.py`；utility `swift build`、`bash scripts/run-tests.sh`、`bash scripts/e2e-settings.sh`、`python3 scripts/gen-contracts.py --check`、`python3 scripts/check-contracts.py`、`python3 scripts/check-overfitting.py`。
- 提交/推送/部署只在门禁通过后执行；批准前只允许写本计划目录。

## 每阶段收口门禁

每个阶段以 G 任务收口（G0-G4），缺一项不得进入下一阶段：

| 项 | 要求 | 证据落盘 |
|---|---|---|
| 可观测性验收 | 本阶段新增事件/指标在真实日志与 `/metrics`、`/api/runtime/status` 中出现；脱敏扫描无正文/JWT/凭据；低基数标签 | `reviews/stage-N/observability.md` |
| 暴力测试 | 按「暴力测试方案」执行本阶段用例；无崩溃、无越权、无数据损坏；失败修复后重跑 | `reviews/stage-N/bruteforce.md` |
| 实跑 | 真实启动角色进程/mock 企业网关/LLM 执行本阶段主路径；非仅单测 | `reviews/stage-N/run.md` |
| 影响点检查 | 对改动符号/文件执行 `project_impact`（direction=callers, depth≥2），核对调用方；工具无结果时写明未取得，不默认全部 | `reviews/stage-N/impact.md` |
| 两次独立 Review | Review 1（架构/安全/隔离/契约）与 Review 2（一致性/迁移/性能/观测）；阻断与应修项修复并定向复核关闭 | `reviews/stage-N/review-1.md`、`review-2.md` |
| VM 隔离 E2E | VM `utility-env` 内临时 HOME/端口/合成数据复跑本阶段场景；生产凭据/数据零访问；清理临时环境 | `reviews/stage-N/vm-e2e.md` |
| 个人与租户实测 | 个人：local 模式只读 smoke 证实既有 MCP/recall/remember/proxy/设置正常、个人旧数据可用；租户：mock 企业网关 JWKS/JWT 多租户多用户场景通过 | `reviews/stage-N/personal-tenant.md` |
| 提交推送 | 两仓定向门禁退出码 0；按明确文件列表提交并推送；工作区干净 | 提交哈希与 `git status --short` 输出 |

## 暴力测试方案

| 类别 | 用例 | 目标 | 阶段 |
|---|---|---|---|
| JWT 畸形与边界 | 超长/嵌套 claim、错误 alg、none 算法、畸形 base64、错误签名、未知 kid、密钥轮转、时钟偏移边界、JWKS 超时/500/超大响应 | 全部拒绝且无异常崩溃；缓存与强刷限频生效 | G0 |
| scope 注入 | `scope_id` 含 `/`、`..`、空字节、超长、他租户 id、不存在 id；缺 `scope_ids` claim | 全部 `scope_invalid`；不创建越界 scope/目录 | G0 |
| 迁移破坏 | 迁移中 kill、断点续跑、重复执行、损坏 SQLite、只读库、备份失败、v11 混合 scope 数据 | 备份先于写、可续跑、幂等、损坏隔离重建 | G0、G1 |
| 随机越权矩阵 | 随机 user/scope/操作组合（读写/扩展/删除/状态/合并/沉淀/归档/快照/项目工具），含他人 node id | 零越权命中、零副作用、全部错误码正确 | G1、G4 |
| 并发与竞态 | 双用户同时写同内容/同实体、并发 forget 与读、outbox 并发 drain、租约竞争、并发 registration | 无覆盖、无重复、最终一致 | G1、G2 |
| 分层网络压力 | 大量节点/边/network、建边批次超限、重放预算耗尽、跨层 promotion 并发 | 返回 `truncated/remaining` 可续跑；不阻塞主路径 | G2 |
| 进程/缓存串扰 | 两租户两用户并发请求，随机命中 trace/同义词/embedder/reranker/quality/prompt/notes/proxy/usage | 无跨租户/跨用户返回；指标/日志归属正确 | G2 |
| 代理与上游故障 | 上游超时/断连/429/5xx、错误 provider/缺 key、畸形 SSE/JSON、超大响应 | 既有失败分类与重试语义保持；身份/usage 正确 | G2 |
| 项目与配置攻击 | 路径逃逸、符号链接、配置超大/循环/非法类型、敏感键、恶意 provider 字段 | `project_path_denied`/忽略敏感键/不崩溃；不读越界文件 | G3 |
| 资源上限 | 队列满、超大 payload、日志超长、快照超分片、索引满 | 返回预算定义行为与续跑信息；无无界内存增长 | 各阶段 |
| 长时间混合压测 | G4 中组合以上用例持续运行并随机故障注入（kill worker、断 JWKS、锁库） | 无数据损坏、可恢复到一致状态 | G4 |

## 可观测性方案

- 新增事件（契约 `observability.json` 同步）：`auth_denied`、`invalid_token`、`jwks_refresh`、`jwks_fetch_failed`、`jwks_stale`、`scope_resolved`、`scope_invalid`、`cross_scope_denied`、`project_config_loaded`、`project_config_invalid`、`project_config_secret_rejected`、`project_path_denied`、`migration_started/progress/completed/backup_failed`、`legacy_scope_backfill`、`entity_merge_blocked_cross_scope`、`promotion_started/completed/denied`、`consolidate_truncated`、`network_build_truncated`、`proxy_auth_denied`、`usage_scope_missing`、`llm_profile_resolved`、`scope_rebuild`。
- 指标（低基数，禁止 user_id/scope_id 等高基数标签）：`agent_gateway_auth_denied_total{reason}`、`agent_gateway_scope_denied_total{reason}`、`agent_gateway_jwks_age_seconds`、`agent_gateway_scope_backfill_remaining`、`agent_gateway_consolidate_remaining`、`agent_gateway_network_build_remaining`、`agent_gateway_projection_remaining`、`agent_gateway_components_ready{component}`。
- 日志字段：每条事件含 `role/event/request_id/trace_id/tenant_id/scope_id/mode/duration_ms/error_code`；`user_id`/`agent_id` 仅哈希或截断展示；禁止记忆/查询正文、提示词、JWT 原文、凭据、完整文件内容。
- 端点：`/health` 增加 `auth_mode` 与租户就绪摘要（additive）；`/api/runtime/status` 支持 `scope_id` 查询并返回本阶段队列/迁移/续跑状态；`/metrics` 增加上述指标。
- 验收：每阶段 G 任务的 `observability.md` 记录事件触发、字段、脱敏扫描命令与输出；`observability.json` 发点校验通过。

## 交付分档

| 阶段 | 范围 | 交付标准 |
|---|---|---|
| MVP | T1-T10 + G0、G1 | JWT 验签、多用户请求上下文、scope 存储与过滤、旧数据迁移、项目配置 loader、核心检索/画像/cold 不越权；单租户内多用户可用并通过阶段收口 |
| 完整版 | T1-T22 + G0-G4 | 分层神经网/沉淀/三检索模式、多租户完全隔离收口、proxy/LLM 路由、项目注册表、utility 适配、契约文档、越权矩阵与全量实测全部通过 |
| 增强 | 阶段 4 后的增强档 | 按 scope 快照导出 UI、promotion 审批工作台、跨层统计与性能优化（不阻塞本次验收） |

## 存储与迁移

| 场景 | 行为 |
|---|---|
| 首次运行（无数据文件） | `scopes` 表创建 `tenant:<tenant_id>`、`tenant_public:<tenant_id>` 与 `personal:<user_id>`；不预建用户/部门，按请求/配置登记；`memory_graph.sqlite` 按 v12 建表 |
| 有旧格式数据（schema ≤ v11） | 迁移前 `VACUUM INTO <root>/memory_graph.pre-scope-<timestamp>.sqlite`，失败则中止迁移；新增列后回填：节点/边 `owner_scope_id = personal:<legacy_user_id>`（local 租户取 `GATEWAY_USER_ID` 或 `local`），`entities`/`aliases`/`anchors`（含 self）按同 scope 拆分，`anchor_summaries` 按 scope 重建键；冷层 payload 按现有 `user_id` 回填 `scope_id`（缺失统一归默认个人 scope）；500 行/批、支持 cursor 续跑 |
| 数据文件解码失败 | 沿用损坏 quarantine（移入 `~/.Trash/<name>.<tenant>.corrupt-<timestamp>`）后重建空库；scope 表损坏时重建并用全量 scan 回填默认 personal scope，记 `scope_rebuild`；图库/快照沿用既有备份与校验流程 |
| 旧版本程序写回 | 旧版本忽略新增列，写入节点 `owner_scope_id` 为 NULL/空；新版本投影与全量扫描按图层 user_id 回填为默认 personal scope 并记 `legacy_scope_backfill`；旧版本在共享多用户库仍会跨用户读写，混跑期间禁止多用户接入 |
| 旧版本读到新数据 | 图库 v12 新列不破坏旧查询；旧版本检索无 scope 过滤，多用户库必须整套回滚：停新角色进程 → `git revert` 本计划提交 → 用 `VACUUM INTO` 备份恢复 `memory_graph.sqlite` 并恢复 Qdrant 备份目录（旧文件先移入废纸篓）；项目配置 v2 写入 `graph.*` 同时保留旧顶层 `includes/excludes/languages` 镜像，旧 `ScannerConfig` 可读；`memory_sync.sqlite`/`scheduler_state.sqlite` 可移入废纸篓重建 |

## 性能与资源预算

| 项 | 上限 | 超限行为 | 超限后续跑与完整性 | 验收基线 |
|---|---|---|---|---|
| JWT 验签与 JWKS | 本地验签 ≤ 2 ms/请求；JWKS 拉取超时 3 s；成功缓存 300 s；强制刷新 ≤ 1 次/60 s | 拉取失败用上次成功 JWKS ≤ 900 s；超期或未知 kid 返回 401 `invalid_token` 并记 `jwks_stale`/`jwks_fetch_failed` | 后台按 kid 轮转重试并刷新缓存；请求可重试 | 双租户并发鉴权无串租户，JWKS 不可用 fail-closed |
| v12 迁移回填 | 500 行/批，单批事务；备份单次 | 单批失败回滚该批并保留 cursor；备份失败中止迁移 | CLI `--cursor/--limit` 续跑，输出 `truncated/remaining/next_cursor` | 中断后续跑无重复无丢失，行数校验一致 |
| 检索候选与扩展 | 每 scope 256 候选/臂；扩展后合计 ≤ 600 条 | 返回 `truncated: true` 与 `remaining` | 请求参数 `cursor`/`limit` 续取下一页 | 多用户下所有结果均属可读 scope |
| 神经网建边/传播 | 每批 200 对候选，单 network 每轮 ≤ 100 批；传播深度默认 ≤ 3 | 返回 `truncated`/`remaining`，不耗尽主线程 | 游标 `next_cursor` 续跑；下轮调度继续 | 10 倍数据量下不阻塞 edge 主路径 |
| 沉淀/摘要刷新 | 每 scope 每轮 ≤ 200 条；单次 LLM 超时走 `llm.timeout` | 返回 `truncated` 与剩余数，记 `consolidate_truncated` | 按 scope 队列分轮续跑 | 跨 scope 不混入，续跑最终收敛 |
| 快照导出 | 每分片 64 MB；单次导出总超时 600 s | 记录已写分片与 cursor，状态 `truncated` | manifest 记分片数，恢复前校验完整性；按 `--cursor` 续导 | 大租户导出可中断续跑且校验一致 |
| 进程内缓存 | 每 `(tenant_id, scope_id)` 上限 128 条 | LRU 淘汰并重算 | 异步重建不阻塞 | 缓存键不存在跨租户/跨 scope 命中的测试 |
| 日志与指标 | 单条 JSON ≤ 4 KB；禁止正文/凭据/JWT；指标低基数 | 截断并记 `truncated`；高基数标签拒绝登记 | 轮转按角色/租户分文件 | 脱敏扫描测试通过 |

## 文件结构

| 文件 | 动作 | 职责 |
|---|---|---|
| `agent-gateway/src/agent_gateway/core/principal.py` | 新建 | `Principal`、`ScopeRef`、`ScopeFilter` 冻结类型与校验 |
| `agent-gateway/src/agent_gateway/core/auth.py` | 新建 | JWT 验签、JWKS 缓存/轮转、auth mode 与错误映射 |
| `agent-gateway/src/agent_gateway/core/scope.py` | 新建 | scope 层级解析、可读 scope 计算、scope 归属校验 |
| `agent-gateway/src/agent_gateway/core/project_config.py` | 新建 | 项目统一 JSON 配置 loader/校验/热重载 |
| `agent-gateway/src/agent_gateway/core/project_registry.py` | 新建 | 租户项目注册表与路径白名单 |
| `agent-gateway/src/agent_gateway/core/tenant.py` | 修改 | `RequestContext` 扩展、一租户多用户 resolver |
| `agent-gateway/src/agent_gateway/core/storage.py` | 修改 | schema v12 迁移与 `scopes`/`networks` 表 |
| `agent-gateway/src/agent_gateway/core/project_paths.py` | 修改 | 项目配置与状态目录常量 |
| `agent-gateway/src/agent_gateway/core/config.py` | 修改 | auth/llm profile/scope 配置访问器（context-aware） |
| `agent-gateway/src/agent_gateway/core/config_schema.py` | 修改 | 登记新增配置键与 env 映射 |
| `agent-gateway/src/agent_gateway/services/edge/app.py` | 修改 | JWT 认证中间件、Principal 注入、安全默认值 |
| `agent-gateway/src/agent_gateway/services/edge/routes.py` | 修改 | 项目注册表校验、LLM provider/profile 路由入参 |
| `agent-gateway/src/agent_gateway/services/ipc/protocol.py` | 修改 | IPC 信封携带 Principal/ScopeRef |
| `agent-gateway/src/agent_gateway/services/ipc/server.py` | 修改 | 严格租户/用户/scope 校验，空值拒绝 |
| `agent-gateway/src/agent_gateway/services/memory/worker.py` | 修改 | 按请求 Principal/ScopeRef 绑定运行时 |
| `agent-gateway/src/agent_gateway/services/memory/store.py` | 修改 | v12 表结构与 scope 列/索引 |
| `agent-gateway/src/agent_gateway/services/memory/hot.py` | 修改 | 写入/去重/召回按 scope，cold 矛盾检测过滤 |
| `agent-gateway/src/agent_gateway/services/memory/service.py` | 修改 | 工具探针提取 Principal/ScopeFilter，按 id 属主校验 |
| `agent-gateway/src/agent_gateway/services/memory/anchors.py` | 修改 | per-scope self 锚点与画像、列表、模糊匹配过滤 |
| `agent-gateway/src/agent_gateway/services/memory/anchor_facts.py` | 修改 | 事实/关系按可读 scope 查询 |
| `agent-gateway/src/agent_gateway/services/memory/anchor_summary_store.py` | 修改 | 摘要主键含 scope |
| `agent-gateway/src/agent_gateway/services/memory/entities.py` | 修改 | 实体/别名 per-scope 唯一与解析 |
| `agent-gateway/src/agent_gateway/services/memory/entity_merge.py` | 修改 | 仅同 scope 合并，跨 scope 生成提案 |
| `agent-gateway/src/agent_gateway/services/memory/consolidate.py` | 修改 | 按 scope 沉淀/折叠/矛盾检测，禁止跨 scope supersede |
| `agent-gateway/src/agent_gateway/services/memory/promotion.py` | 新建 | 跨层晋升与审计 |
| `agent-gateway/src/agent_gateway/services/memory/network.py` | 修改 | networks 容器与 network 内查询 |
| `agent-gateway/src/agent_gateway/services/memory/network_build.py` | 修改 | 按 scope/network 建网与建边 |
| `agent-gateway/src/agent_gateway/services/memory/attractor.py` | 修改 | 按 network 传播激活 |
| `agent-gateway/src/agent_gateway/services/memory/replay.py` | 修改 | 按 network 采样与预算 |
| `agent-gateway/src/agent_gateway/services/memory/strength.py` | 修改 | 按 network 衰减/强化 |
| `agent-gateway/src/agent_gateway/services/memory/projection.py` | 修改 | outbox/orphan/投影按 scope |
| `agent-gateway/src/agent_gateway/services/memory/lifecycle.py` | 修改 | 按 scope 留存/归档/purge |
| `agent-gateway/src/agent_gateway/services/memory/snapshot.py` | 修改 | manifest 记录 tenant/scope，按 scope 过滤导出与恢复校验 |
| `agent-gateway/src/agent_gateway/services/retrieval/arms/recall.py` | 修改 | hot/cold/episode 统一 scope 过滤 |
| `agent-gateway/src/agent_gateway/services/retrieval/arms/lexical.py` | 修改 | 全量扫描按 scope 过滤与缓存键 |
| `agent-gateway/src/agent_gateway/services/retrieval/arms/semantic.py` | 修改 | 按 scope 解析实体/节点 |
| `agent-gateway/src/agent_gateway/services/retrieval/arms/associative.py` | 修改 | 仅可读 network/scope 传播 |
| `agent-gateway/src/agent_gateway/services/retrieval/pipeline.py` | 修改 | 入口注入 ScopeFilter 与三检索模式 |
| `agent-gateway/src/agent_gateway/services/memory/graph.py` | 修改 | 图工具按 scope，id 读取属主校验 |
| `agent-gateway/src/agent_gateway/services/retrieval/trace.py` | 修改 | trace 目录与查询按租户/scope |
| `agent-gateway/src/agent_gateway/core/synonyms.py` | 修改 | 按 context 加载同义词 |
| `agent-gateway/src/agent_gateway/core/embedder.py` | 修改 | query 缓存键含 tenant/scope |
| `agent-gateway/src/agent_gateway/services/retrieval/rerank.py` | 修改 | 请求级状态与 scope 隔离 |
| `agent-gateway/src/agent_gateway/services/proxy/token_proxy.py` | 修改 | 入站 JWT、多租户多用户 usage |
| `agent-gateway/src/agent_gateway/services/proxy/proxy_models.py` | 修改 | usage 查询按主体过滤，移除 `default_local()` |
| `agent-gateway/src/agent_gateway/services/proxy/proxy_config.py` | 修改 | provider profile 路由（名/profile/body.model） |
| `agent-gateway/src/agent_gateway/llm/client.py` | 修改 | `default_target(context, profile)` 与显式 target 传递 |
| `agent-gateway/src/agent_gateway/services/rest/routes.py` | 修改 | `/api/llm/chat` 接受 profile/provider 与项目上下文 |
| `agent-gateway/src/agent_gateway/services/graph/project_scan.py` | 修改 | 统一项目配置 loader，增量索引共用 |
| `agent-gateway/src/agent_gateway/services/graph/indexer.py` | 修改 | 增量索引读取项目过滤配置 |
| `agent-gateway/src/agent_gateway/services/mesh/transport.py` | 修改 | 出站带租户标识/peer 绑定 |
| `agent-gateway/tests/bruteforce/` | 新建 | 暴力测试套件（按阶段分文件） |
| `agent-gateway/contracts/*.json` | 修改/新建 | auth/scope/project-config/错误码/可观测契约 |
| `utility/Sources/Scanner/ScannerConfig.swift` | 修改 | 读取统一项目配置全部字段 |
| `utility/Sources/Workspace/WorkspaceModel.swift` | 修改 | 工作区关联项目配置/令牌引用展示 |
| `utility/Sources/Core/GatewayConfigWriter.swift` | 修改 | 新增 auth/llm profile 配置写入契约 |
| `utility/Sources/Gateway/*.json` | 修改 | 逐字节同步 gateway 契约 |
| `utility/.agent/plans/2026-12-25-gateway-multitenant/reviews/stage-{0..4}/` | 新建 | 每阶段收口证据与 Review 报告 |
| `agent-gateway/README*.md`、`docs/`、`CLAUDE.md`、utility 架构文档与 `default-config.yaml` | 修改 | 同步配置/契约/操作说明与迁移步骤 |

## 依赖图

```mermaid
flowchart TD
    T0[T0 旧计划归档] --> T1[T1 身份与作用域契约]
    T1 --> T2[T2 v12 迁移]
    T1 --> T3[T3 项目统一配置]
    T1 --> T4[T4 JWT 验签与认证模式]
    T4 --> T5[T5 租户安全与 mesh]
    T5 --> G0[G0 阶段 0 收口]
    T2 --> T6[T6 请求上下文与 IPC]
    T4 --> T6
    G0 --> T6
    T2 --> T7[T7 Scope 解析与过滤入口]
    T6 --> T7
    T7 --> T8[T8 记忆数据面 scope 化]
    T7 --> T9[T9 检索与工具 scope 化]
    T8 --> T11[T11 cold 层 scope]
    T9 --> T11
    T8 --> T10[T10 画像与实体 scope 化]
    T9 --> T10
    T11 --> G1[G1 阶段 1 收口]
    T10 --> G1
    G1 --> T12[T12 沉淀与 promotion]
    T9 --> T12
    T10 --> T12
    T8 --> T13[T13 分层神经网]
    T6 --> T14[T14 进程状态隔离]
    T4 --> T15[T15 token-proxy 多用户]
    T6 --> T15
    T7 --> T16[T16 检索三模式]
    T9 --> T16
    T12 --> G2[G2 阶段 2 收口]
    T13 --> G2
    T14 --> G2
    T15 --> G2
    T16 --> G2
    G2 --> T17[T17 LLM 路由]
    T3 --> T17
    G2 --> T18[T18 项目注册表与路径白名单]
    T3 --> T18
    T6 --> T18
    T17 --> T19[T19 utility 适配]
    T18 --> T19
    T19 --> T20[T20 契约与文档]
    T20 --> G3[G3 阶段 3 收口]
    G3 --> T21[T21 越权与隔离矩阵]
    T21 --> T22[T22 隔离端到端]
    T22 --> G4[G4 阶段 4 收口与提交推送]
```

## 任务

完整任务明细（文件、接口、验收、验证、步骤）见 [tasks.md](tasks.md)，索引如下：

| 编号 | 任务 | 依赖 | 规模 |
|---|---|---|---|
| T0 | 旧计划归档与取代记录 | 无 | XS |
| T1 | 身份/作用域契约与数据模型 | T0 | M |
| T2 | schema v12：scopes 表、scope 列与旧数据回填 | T1 | M |
| T3 | 项目统一配置 `.agent-gateway/config.json` schema、loader 与契约 | T1 | M |
| T4 | JWT 验签器、auth mode 与安全默认值 | T1 | M |
| T5 | 租户启动安全校验、mesh 租户标识与 gatewayId | T4 | M |
| G0 | 阶段 0 收口（可观测性/暴力/实跑/影响点/两次 Review/VM E2E/实测/提交） | T5 | M |
| T6 | 请求上下文多用户扩展与 IPC/worker 传递 | T2,T4,G0 | M |
| T7 | Scope 解析、层级与 ScopeFilter 注入 | T2,T6 | M |
| T8 | 记忆数据面 scope 化（hot/投影/outbox/生命周期） | T7 | M |
| T9 | 检索臂、图工具与按 id 操作的 scope 化 | T7,T8 | M |
| T10 | 多用户画像：self 锚点、实体、别名、锚点摘要 | T8,T9 | M |
| T11 | cold 层 scope：payload、point id、归档、校准、矛盾检测 | T8,T9 | M |
| G1 | 阶段 1 收口（同上全套门禁与提交） | T10,T11 | M |
| T12 | 分层沉淀、规则沉淀与 promotion 流程 | T9,T10 | M |
| T13 | 分层神经网：networks、构建、传播、重放、强化 | T8 | M |
| T14 | 进程级状态与缓存隔离 | T6 | M |
| T15 | token-proxy 多用户/多租户与 usage 查询 | T4,T6 | M |
| T16 | 检索三模式（严格个人/按授权/租户公共层） | T7,T9 | M |
| G2 | 阶段 2 收口（同上全套门禁与提交） | T12,T13,T14,T15,T16 | M |
| T17 | LLM 路由：provider profile、项目偏好与内部 target | T3 | M |
| T18 | 项目注册表与 project 路径白名单 | T3,T6 | M |
| T19 | utility 客户端适配与配置同步 | T17,T18 | M |
| T20 | 跨仓契约、生成器、文档与迁移说明 | T12,T13,T15,T16,T19 | M |
| G3 | 阶段 3 收口（同上全套门禁与提交） | T20 | M |
| T21 | 越权与隔离回归矩阵测试 | G3 | M |
| T22 | 隔离端到端验证（双租户、多用户、分层、JWT） | T21 | M |
| G4 | 最终验收收口：全量暴力/VM E2E/两次最终 Review/全量门禁/状态与提交推送 | T22 | M |

## 各阶段完整计划

### 阶段 0：基座（T0-T5、G0）

**阶段目标：** 锁定身份/作用域契约、schema 与迁移路径，落 JWT 验签与默认安全，建立项目统一配置格式，收口租户启动与 mesh 安全。

**范围与交付物：** T0 归档旧计划；T1 `Principal`/`ScopeRef`/`ScopeFilter`/JWT claims/错误码契约与配置 schema 登记；T2 `scopes`/`networks` 表、v12 列、回填与备份、旧数据归默认个人 scope；T3 `.agent-gateway/config.json` v2 + loader + 契约 + 兼容读旧顶层字段；T4 JWT 验签（JWKS、issuer/audience/exp/nbf、轮转缓存）、auth mode、`enforce_security` 默认 True、移除信任自报身份头；T5 非回环启动校验全部租户、mesh 出站带租户标识、gatewayId 唯一。

**可观测性要求：** `auth_denied`、`invalid_token`、`jwks_refresh/fetch_failed/stale`、`scope_invalid`、`scope_resolved`、`project_config_loaded/invalid/secret_rejected`、`migration_started/progress/completed/backup_failed`、`legacy_scope_backfill`；日志脱敏与低基数指标验收。

**暴力测试：** 畸形/超长 JWT、错误 alg、未知 kid、JWKS 超时/500、时钟偏移边界、scope_id 路径注入、迁移中断/损坏/只读/续跑、并发启动校验、项目配置损坏/敏感键。

**实跑：** 真实启动 edge/memory-worker/scheduler-worker/token-proxy + 本地 mock JWKS，验证两租户 JWT、local 回环、健康检查与迁移续跑。

**影响点检查：** 对 `TenantContext`、`RequestContext`、`build_asgi`、`authenticate_request`、`load_project_config`、`migrate_v12` 做 `project_impact` 调用方核对。

**两次 Review：** Review 1（鉴权/安全/契约/迁移）；Review 2（默认安全/兼容/错误码/观测/回滚）。

**VM 隔离 E2E：** 在 VM `utility-env` 用临时 HOME/端口运行 v11→v12 迁移、两租户 JWT、local 模式 smoke，清理环境。

**个人与租户实测：** 个人：本机 local 模式只读 smoke（MCP recall/remember、proxy 转发、设置读取），不改生产配置/数据，确认旧数据归个人 scope 且正常使用；租户：mock 企业网关签发两租户 JWT 实测。

**门禁与提交推送：** 按「每阶段收口门禁」逐项留证后提交推送两仓改动。

**回滚：** 回退本阶段提交；数据库用迁移前 `VACUUM INTO` 备份恢复（先停进程，旧库文件移入废纸篓）；新增 `scopes`/`networks` 表可保留不影响旧版本读取。

### 阶段 1：多用户与数据面（T6-T11、G1）

**阶段目标：** 请求级 `Principal + ScopeRef` 贯穿 edge→IPC→worker→memory；记忆/检索/画像/cold 全链路按 scope fail-closed 隔离。

**范围与交付物：** T6 `RequestContext`/IPC 信封扩展、一租户多用户 resolver、IPC 严格校验（禁止空 user 跳过）、worker 按请求绑定；T7 scope 层级解析与可读 scope 计算、`ScopeFilter` 注入 retrieval pipeline；T8 hot/投影/outbox/orphan/生命周期/归档/snapshot scope 化；T9 所有检索臂、图工具、memory tools 按 scope 过滤与按 id 属主校验、`visible_to` 重做；T10 per-scope self 锚点/画像/实体/别名/合并/锚点摘要；T11 cold payload/point id/查询/归档/校准/矛盾检测按 scope。

**可观测性要求：** `scope_invalid`、`cross_scope_denied`、`legacy_scope_backfill`、`entity_merge_blocked_cross_scope`、`scope_rebuild`；按 scope 的拒绝计数（无用户正文标签）。

**暴力测试：** 随机越权矩阵（user/scope/操作随机组合含他人 node id）、并发双用户写同内容/同实体/删除/合并、按 id 越权读写删、payload 上限、scope 缺失 fail-closed、outbox 并发 drain、迁移续跑回归。

**实跑：** 真实服务启动双用户/双租户，经 MCP/REST 调用 remember、recall、memory_get、memory_expand、forget、anchor_get 验证隔离。

**影响点检查：** 对 `MemoryService`、`hot`、`retrieval` 各 arm、`anchors`、`entities`、`projection`、`ScopeFilter` 相关符号做 `project_impact`。

**两次 Review：** Review 1（隔离/越权/画像/cold）；Review 2（并发/一致性/性能/观测/迁移回填）。

**VM 隔离 E2E：** VM `utility-env` 内同租户两用户 + 双租户检索/画像/cold/快照场景，合成数据，清理环境。

**个人与租户实测：** 个人：local 单用户回归 + 既有 MCP/recall 行为 smoke，不影响正常使用；租户：两租户两用户实测跨用户不可见不可改。

**门禁与提交推送：** 按收口门禁留证后提交推送两仓改动。

**回滚：** 回退本阶段代码提交；停进程后按阶段 0 备份恢复图库，Qdrant 冷层由既有备份恢复；测试环境可移入废纸篓重建。

### 阶段 2：分层与运行面（T12-T16、G2）

**阶段目标：** 沉淀/规则/神经网/检索按可配置层级分层；进程级状态与 proxy 多用户多租户收口。

**范围与交付物：** T12 consolidate/摘要折叠/矛盾检测/规则沉淀按 scope 与 promotion 流程（个人→部门→企业/公共），跨 scope 禁止 supersede；T13 `networks` 容器与 neurons/synapses/activation/replay/strength 的 network/scope 化、跨层 promotion 边；T14 trace/synonyms/embedder query cache/reranker/quality/prompt cache/notes/graph cache 按租户/scope 分键；T15 token-proxy 入站 JWT、usage 查询按主体过滤（移除 `default_local()`）、多租户进程/端口策略；T16 检索三模式映射到 ScopeFilter（`personal`/`authorized`/`global`=租户公共层）。

**可观测性要求：** `promotion_started/completed/denied`、`consolidate_truncated`、`network_build_truncated`、`proxy_auth_denied`、`usage_scope_missing`、`llm_profile_resolved`；所有事件带 tenant_id 与 scope_id。

**暴力测试：** 并发沉淀/折叠/矛盾检测、神经网建边/传播/重放/预算压力、队列满/超时/取消、promotion 越权、两租户两用户并发串扰（trace/同义词/embedder/reranker/quality/prompt/notes/proxy/usage）、上游超时/断连/429/5xx。

**实跑：** 真实启动 scheduler-worker、memory-worker、token-proxy，触发沉淀/网络任务/三检索模式/proxy 多用户请求并检查日志与端点。

**影响点检查：** 对 `consolidate`、`network_build`、`attractor`、`replay`、`strength`、`trace`、`embedder`、`rerank`、`token_proxy`、`scope_filter_for` 做 `project_impact`。

**两次 Review：** Review 1（分层模型/跨层权限/supersede 隔离）；Review 2（并发/预算/代理身份/观测/泄漏）。

**VM 隔离 E2E：** VM `utility-env` 内分层沉淀/promotion/神经网/三检索模式/proxy 多用户场景，清理环境。

**个人与租户实测：** 个人：local 模式定时任务、proxy 转发、召回 smoke 正常；租户：多用户沉淀互不串、三模式授权、proxy usage 归属实测。

**门禁与提交推送：** 按收口门禁留证后提交推送两仓改动。

**回滚：** 回退本阶段提交；`networks` 新表保留；移入废纸篓 `memory_sync.sqlite`/`scheduler_state.sqlite` 后由恢复的图库快照重建；Qdrant 先备份不删除。

### 阶段 3：项目与客户端（T17-T20、G3）

**阶段目标：** LLM 按项目/租户 profile 路由，项目路径受租户注册表约束，utility 读取统一项目配置并同步契约文档。

**范围与交付物：** T17 `llm.profiles` 配置、`default_target(context, profile)`、内部 LLM 与 `/api/llm/chat` 接受 profile/provider、proxy provider profile 路由、项目配置 `llm.providerProfile` 解析（不含凭据）；T18 租户项目注册表与 `project_lookup/project_impact/graph` 路径白名单校验；T19 utility `ScannerConfig` 读取完整项目配置、工作区关联、令牌存钥匙串、配置面同步；T20 跨仓契约导出/生成/逐字节同步、README 双语、CLAUDE/AGENTS/docs 与迁移说明。

**可观测性要求：** `project_config_loaded/invalid`、`project_path_denied`、`llm_profile_resolved`（仅 profile 名与 tenant，不含 endpoint 密钥）；项目配置/路径拒绝事件含 request_id 与原因。

**暴力测试：** 路径逃逸（`..`、绝对路径、符号链接、超长路径）、未登记项目、配置超大/循环/非法类型/恶意字段、LLM profile 错误端点/超时/缺 key、utility 契约/设置回归。

**实跑：** 真实启动 gateway 与 utility/CLI：项目配置读取、项目工具、LLM 路由到 mock provider、proxy profile 路由；本机个人使用 smoke 不改生产配置。

**影响点检查：** 对 `default_target`、`resolve_llm_target`、`project_lookup`、`project_impact`、`ScannerConfig`、`GatewayConfigWriter` 做 `project_impact`。

**两次 Review：** Review 1（项目配置安全/路径白名单/凭据不泄露/契约）；Review 2（LLM 路由兼容/utility 同步/回滚/观测）。

**VM 隔离 E2E：** VM `utility-env` 内项目配置/路径逃逸/LLM profile/utility 设置与档案场景，清理环境。

**个人与租户实测：** 个人：本机只读 smoke 验证现有设置、项目配置读取、MCP/项目工具与 LLM 调用正常，个人正常使用不受影响；租户：mock 企业网关多租户项目隔离 + LLM profile 路由实测。

**门禁与提交推送：** 按收口门禁留证后提交推送两仓改动。

**回滚：** 回退两仓本阶段提交；恢复旧契约副本并重跑生成器；项目配置 v2 保留旧顶层 graph 字段镜像；不删除用户项目配置。

### 阶段 4：最终验证与全量收口（T21-T22、G4）

**阶段目标：** 用越权矩阵、隔离端到端、全量暴力测试、两轮最终独立 Review、VM 全量 E2E 与个人/租户实测证明全部隔离与分层成立，并完成全量门禁、状态记录与提交推送。

**范围与交付物：** T21 双租户 × 多用户 × 多 scope × 各读写删合并沉淀归档快照缓存矩阵回归；T22 隔离端到端（临时 HOME/root、mock 企业网关 JWKS/JWT、双租户互访拒绝、多用户、三检索模式、项目配置、LLM profile、旧库迁移与续跑、降级读取）；G4 聚合全阶段暴力测试与长时混合压测、全量 VM `utility-env` E2E、个人长期 smoke 与租户全场景实测、两次最终独立 Review 与修复关闭、两仓全量门禁与状态回勾、提交推送。

**可观测性要求：** E2E 断言关键日志字段含身份与 scope 归属、拒绝原因错误码、指标与端点输出；Review 核对可观测性/脱敏承诺与实际输出一致；`observability.json` 发点校验通过。

**暴力测试：** 全阶段用例回归 + 长时混合压测 + 随机故障注入（kill worker、断 JWKS、锁库、队列满），无数据损坏并可恢复一致。

**实跑：** 两仓真实进程、真实 utility app/CLI、真实 Qdrant/SQLite、mock 企业网关与 LLM 全链路实跑，留存输出摘要。

**影响点检查：** 全量改动文件与关键符号的 `project_impact` 汇总核对，确认两仓调用方无遗漏。

**两次 Review：** 最终 Review 1（安全/鉴权/隔离/契约/文档）与 Review 2（迁移/一致性/性能/可观测性/回滚），阻断/应修项全部关闭并定向复核。

**VM 隔离 E2E：** VM `utility-env` 全量场景复跑（基线 + 全部阶段场景），生产零访问，清理临时环境。

**个人与租户实测：** 个人：本机 local 模式长期使用 smoke（MCP 工具、recall/remember、代理转发、设置、项目配置）确认不影响正常使用、旧数据可读、无越权/性能回归；租户：mock 企业网关下多租户/多用户/分层/三模式/LLM profile/proxy 全场景实测。

**门禁与提交推送：** 两仓全量验证命令退出码 0，检查点 A-E 全勾，状态与遗留项记录，按文件列表提交并推送。

**回滚：** 每个阶段保持可 `git revert` 的提交边界；验收失败按阶段回退到最近检查点，保留迁移备份与 Review 记录；不删除原数据。

## 检查点

### 检查点 A（阶段 0，T0-T5 + G0 后）

- [x] JWT 正反用例与默认安全通过；非回环无有效 JWT 拒绝启动；local 模式回归通过
- [x] v12 迁移在 v11 备份库演练成功、可续跑、旧数据归个人 scope；项目配置 loader 与旧字段兼容读取通过
- [x] G0 的可观测性、暴力测试、实跑、影响点、两次 Review、VM 隔离 E2E、个人/租户实测与提交推送全部完成

### 检查点 B（阶段 1，T6-T11 + G1 后）

- [x] 同租户两用户全链路隔离矩阵通过：读写/召回/扩展/画像/实体/cold/归档/快照
- [x] 本地单用户回归、现有单元测试全绿，无 `default_local()` 绕过新路径
- [x] G1 的可观测性、暴力测试、实跑、影响点、两次 Review、VM 隔离 E2E、个人/租户实测与提交推送全部完成

### 检查点 C（阶段 2，T12-T16 + G2 后）

- [x] 分层沉淀/神经网/检索三模式/promotion 验收通过
- [x] trace/quality/notes/usage/proxy/缓存无跨租户跨用户串扰
- [x] G2 的可观测性、暴力测试、实跑、影响点、两次 Review、VM 隔离 E2E、个人/租户实测与提交推送全部完成

### 检查点 D（阶段 3，T17-T20 + G3 后）

- [x] 项目统一配置在 gateway 与 utility 一致读取，路径白名单生效，LLM profile 路由正确
- [x] 两仓契约/生成器/文档/迁移说明同步通过
- [x] G3 的可观测性、暴力测试、实跑、影响点、两次 Review、VM 隔离 E2E、个人/租户实测与提交推送全部完成

### 检查点 E（阶段 4，T21-T22 + G4 后）

- [x] 越权矩阵与隔离 E2E 通过；全量暴力与长时压测通过；两次最终 Review 关闭；全量门禁退出码 0
- [x] G4 的 VM 全量 E2E、个人长期 smoke、租户全场景实测与提交推送全部完成

## 未覆盖输入类

| 输入或条件 | 期望行为 | 对应测试任务 |
|---|---|---|
| JWT 过期/错签/未知 kid/JWKS 不可用 | 401 `invalid_token`，不泄露密钥与 token；缓存过期后拒绝 | T4, G0, T21, T22 |
| JWT 缺 `scope_ids` 或含他租户 scope | 拒绝 `scope_invalid`，不回退个人 scope | T4, T7, G0, T21 |
| 客户端伪造 `x-user-id/x-agent-id/x-tenant-id` | 被 JWT 身份覆盖或拒绝，不改变归属 | T4, T6, G0, T21 |
| 同租户同名实体/相同 cold 内容/同名 project/相同 self 自述 | 按 scope 隔离不合并/不覆盖；跨 scope 只生成提案 | T10, T11, G1, T21 |
| 按 node id 读取/forget/set_status 他用户记忆 | 返回 `not_found`/`scope_invalid`，无副作用 | T9, G1, T21 |
| 项目路径越界/位于白名单外/符号链接逃逸 | `project_path_denied`，不建图、不读文件 | T18, G3, T21 |
| 项目配置损坏/未知字段/缺 version | 未知字段忽略并记日志；解析失败用默认配置并记 `project_config_invalid`，不崩溃 | T3, G3, T21 |
| 旧数据迁移中断/库损坏/旧版本混跑 | cursor 续跑；损坏 quarantine 重建；混跑期禁止多用户接入，回滚按备份恢复 | T2, G0, T22 |
| 多用户共用 proxy/usage/quality/trace | 按主体归属与过滤，查询只返回本主体授权数据 | T14, T15, G2, T21 |
| 跨层 promotion 无权限/无审批 | 拒绝并记录 `promotion_denied`，不产生跨 scope 边 | T12, T13, G2, T21 |
| 队列满/超时/取消/超大 payload | 返回预算定义错误/截断与续跑信息，无无界内存 | 各阶段 G 任务 |
| 日志/指标被注入正文或秘密 | 脱敏扫描失败即阻断阶段门禁 | 各阶段 G 任务 |

## 风险与回滚

| 风险 | 影响 | 缓解 | 回滚 |
|---|---|---|---|
| scope 过滤漏项导致租户内跨用户泄露 | 极高 | `ScopeFilter` 强制入参 fail-closed、SQL 复合约束、矩阵与暴力测试、每阶段两次 Review | 立即停服务；`git revert` 阶段 1 提交；按 `VACUUM INTO` 备份恢复图库（先停进程，旧库移入废纸篓），Qdrant 用迁移前备份目录恢复；审计受影响 scope 并记录 |
| JWT 验签实现缺陷或 JWKS 故障导致全拒或越权 | 高 | 成熟库实现 RSA/EC 验签（禁止自写密码学）、正反用例、fail-closed、JWKS 有限缓存与轮转测试、暴力 JWT 用例 | 回退 T4 提交或经用户授权将租户 `auth.mode` 切回仅回环 local；不改用户数据 |
| v12 迁移中断或回填错误 | 高 | 迁移前 `VACUUM INTO` 强制备份、每批事务、cursor 续跑、行数校验、迁移破坏暴力测试 | 停进程，移入废纸篓当前 `memory_graph.sqlite`，复制回 `memory_graph.pre-scope-<ts>.sqlite` 并重启旧版本；项目配置保留旧顶层镜像 |
| 分层神经网/沉淀改动大引入回归 | 高 | 按 scope 隔离后先保持默认个人层行为，逐任务验收与检查点门禁；现有测试锁行为；阶段 Review | `git revert` 阶段 2 提交；`networks` 等新表保留不影响旧版本；移入废纸篓同步/调度临时库后由图库重投影 |
| 进程级缓存/trace/quality 跨租户泄露 | 高 | 键加入 `(tenant, scope)`、按 root 落盘、并发串扰暴力测试与脱敏扫描测试 | 停服务，移入废纸篓全局 `cache/retrieval`、`quality.sqlite` 等缓存文件并重建；`git revert` 缓存提交 |
| 契约/配置同步遗漏导致宿主构建或设置校验失败 | 中 | T20 统一导出与逐字节校验、utility 运行 `gen-contracts.py --check`/`run-tests.sh`/`e2e-settings.sh` | 回退契约提交与生成文件，恢复 `Sources/Gateway/*.json` 旧副本并重跑生成器；不触碰运行数据 |
| 项目文件被当作授权依据导致越权 | 高 | 项目配置仅声明，服务端用 JWT 身份 + 租户项目注册表校验；路径规范化与 `commonpath` 校验；路径攻击暴力测试 | `git revert` T18 提交；关闭项目路由入口返回 `project_path_denied`；保留注册表备份 |
| 阶段收口跳过或证据缺失 | 高 | G0-G4 强制门禁、检查点 A-E 逐项勾选、Review 报告与暴力/E2E 日志落盘后才允许提交推送 | 未过门禁的阶段不得进入下一阶段；回退该阶段提交并重新收口 |
| 影响个人正常使用 | 高 | 每阶段 local 模式全量回归 + 本机只读 smoke + 个人旧数据可用验证；生产配置/数据零触碰约束 | 回退到上一阶段检查点并恢复 `memory_graph.pre-scope-<ts>.sqlite` 与 Qdrant 备份；local 模式行为保持不变 |
| 范围膨胀导致半成品 | 高 | 交付分档与检查点门禁；每任务独立可测；每阶段 Review 关闭后再推进 | 按检查点回退到最近稳定提交，不继续打补丁；保留备份与 Review 报告 |

## 开放问题

无。三项阻塞问题已在规划期确认（2026-12-25）：旧计划扩展并取代；「全局」仅租户内公共层且跨企业完全隔离；旧数据归入默认个人 scope。用户 2026-12-25 已授权执行期全部调用与每阶段提交推送，授权边界见全局约束。

## 批准记录

- 状态：待批准
- 批准人：
- 批准时间：
