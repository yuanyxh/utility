# 跨仓协议化总纲计划

**目标：** 以 agent-gateway 为唯一协议所有者，先定义全局协议约定，再把两仓全部核心交互面收束为可导出、可校验的契约族，同时完成重复合并、死代码死架构去除、零散逻辑按组合并与文档整理；按小计划逐个交付，每个小计划完成后暂停等用户检查。
**背景：** 两仓当前只有 5 个契约文件（entries/env/graph/data/prompts），配置、REST、MCP 工具、图索引 JSONL、Mesh、运行时状态、记忆生命周期均靠两端手写同步。状态码/错误码、信封、时间、分页、版本等全局约定散落各处，已出现宿主设置死键、契约单向漂移、Qdrant 迁移缺口、两端枚举互抄等问题。
**架构：** gateway 先导出全局协议 `conventions.json` 与各域 `contracts/*.json`（统一顶层 `contract_version` 与 manifest）并自校验；utility 只做消费端生成/校验与打包快照。方向红线：agent-gateway 不依赖 utility，utility 依赖 agent-gateway。
**技术栈：** Python 3.12 / Starlette / pydantic / unittest（gateway）；Swift 6 / AppKit / SPM / Python 校验脚本（utility）。
**计划状态：** P0-P9 已实施并通过 L1/L2 与 VM L3 验证，待用户检查门 J
**依据：** 2026-12-21 用户方向拍板、依赖约束「agent-gateway 不依赖 utility，utility 依赖 agent-gateway」与新增全局协议要求；两仓只读盘点结论；2026-12-21 计划-代码核对结论；`.claude/CLAUDE.md`、`agent-gateway/CLAUDE.md`。

## 非目标

- 不新增用户可见功能；除清理死键/死代码外不改产品行为。依据：本次是协议化治理。
- 不让 gateway 读取 utility 仓、宿主配置、宿主文件或调用 utility 脚本。依据：用户依赖方向约束。
- 不引入跨仓构建依赖或互读副本的双向门禁；gateway CI 只依赖自身仓库，utility CI 只做消费者校验。依据：用户依赖方向约束。
- 不做自动提交/推送；每个小计划完成后停在用户检查门。依据：项目规则与用户本次要求。
- 不做兼容回退开关：契约升级按新架构一次到位，旧字段直接移除，不留开关或配置项。依据：`CLAUDE.md` 维护约束。
- 不修改 `agent-vibe` 种子仓；若需种子化（如 overfitting 脚本）另经 services 派发任务。依据：本次范围限定两仓。

## 全局约束

- 两仓目录：`G = agent-gateway`、`U = utility`（同级工作区下的仓库根，路径一律相对引用）。
- 协议所有权：所有契约、schema、服务语义、数据格式、默认值、枚举、全局协议由 G 定义并导出；U 只消费、适配、校验自身副本。
- 依赖红线：G 的源码/测试/CI 不得读取 U 文件、不得调用 U 脚本；现存 `G/tests/test_no_host_coupling.py` 保留并扩展覆盖「不读 U 契约副本」。
- 校验命令：G 为 `PYTHONPATH=src python -m unittest discover -s tests -t .`、`ruff format --check src tests scripts`、`ruff check src tests scripts`；U 为 `swift build`、`bash scripts/run-tests.sh`、配置改动加 `bash scripts/e2e-settings.sh`。
- 每个小计划完成后必须停下等用户检查，未获确认不得进入下一小计划；不得提交。
- 契约文件禁止截断：超限即拆分文件或构建失败，必须带错误信息与拆分建议。
- 全局协议先于域契约：各域契约中的状态码、错误码、信封、时间、ID、分页、版本字段必须引用 `conventions.json`，不得各自定义同名概念。
- U 侧用户可见文案经 `Sources/Resources/<lang>.json` + `gen-l10n.py`；G 侧用户不可见文本与工具描述英文。
- 删除操作一律移入废纸篓，不物理销毁。

## 复杂度追踪

无。

## 假设

- 假设 A：契约导出产物可稳定放入 `G/contracts/` 并提交，G 侧比对「临时导出 == 已提交」即可完成自检。若不成立，改为由 `minod --check-contracts` 在 G CI 内直接执行。
- 假设 B：U 侧消费者校验统一入口可以用一个 Python 校验模块串联，不改变打包脚本“从 G 导出到 `Sources/Gateway`”的现有流程。若不成立，保留现有打包流程，仅追加统一校验调用。
- 假设 C：`.utility` 旧目录与过期兼容代码经 P0 基线确认后可移除；`runtime.selfManaged` 与 `legacySearch()` 经核对并非死代码，改为收敛双轨而不是直接删除。若不成立，在 P2 检查门确认保留并补文档。
- 假设 D：两仓 `check_overfitting.py` 副本不是基座种子资产（`agent-vibe/seeds` 仅含规则文本，未含脚本）；本期两仓各自保留并同步规则/样例，不跨仓引用；种子化另经 services 派发，不在本计划实施。
- 假设 E：Qdrant（默认 `~/.config/utility/data/qdrant`，含热 collection、`<hot>_archive` 归档 collection 与冷层 collection）是记忆体正文与向量的权威源数据，必须随迁移包快照导出/导入；`/api/retrieval/rebuild` 只能对已存在的 Qdrant collection 重新嵌入（`rebuild.py:_rebuild_hot`/`_rebuild_cold`），不能从 `memory_graph.sqlite` 重建。若不成立，在 P5 检查门前重评。
- 假设 F：全局协议候选清单（状态码/错误码、响应信封、分页/截断、时间与时区、ID/trace、配置优先级与空值语义、并发与原子写、版本协商、命名与序列化、日志字段、健康与就绪、鉴权）先由 P1 产出评估表，纳入项在检查门 B 经用户确认后写入 `conventions.json`。

## 代码核对结论（2026-12-21）

| 核对项 | 结论 | 证据 |
|---|---|---|
| Qdrant 是否为派生物 | 否，是记忆正文/向量/归档层主存储 | `G/services/memory/store.py:41-52` 无正文字段；`hot.py:330-345`、`archive.py:124-142,187-260`；`retrieval/rebuild.py:279-535` |
| 迁移是否已包含 Qdrant | 未包含，仅改写 `mcp.qdrantPath` | `U/Sources/Core/Archive/ArchiveScope.swift:63-80`、`ConfigArchive.swift:423`、`MCPProcessManager.swift:90-98` |
| `selfManaged` 是否死代码 | 否，宿主仍按开关跳过配置 env 注入 | `U/Sources/MCP/PythonScriptRunner.swift:102-112,137-160`、`ConfigTypes.swift:166`、`default-config.yaml:19-21` |
| `legacySearch()` 是否死代码 | 否，但实现过时；gateway 实际读 `search` 配置 | `U/GatewayConfigWriter.swift:41,72-77`、`ConfigTypes.swift:44,71`、`G/services/search/engine_config.py:189,217` |
| quality 是否有 `RSSFilterType` | 否；实际为自由字符串列表 `filterTypes` | `U/Sources/Core/ConfigTypes.swift:774-793`、`RSS/RSSDigestService.swift:471-511`、`G/services/quality/types.py` |
| overfitting 脚本是否种子资产 | 否，两份副本已分叉 | `agent-vibe/seeds` 无脚本；`U/scripts/check-overfitting.py` 与 `G/scripts/check_overfitting.py` 内容不同 |
| `Sources/Gateway` 跟踪范围 | 仅 `README.md`、`data.json`、`graph.json` 被跟踪，其余生成且 gitignore | `git ls-files Sources/Gateway`、`U/.gitignore` |
| `.utility` 残留 | G 仅 `analysis.py:26` 跳过列表；U 有 `FileWatcher.swift:133`、`ScannerConfig.swift:43` | 两仓源码扫描 |
| 行号校正 | `selfManaged` 在 `default-config.yaml:19-21`、`PythonScriptRunner.swift:102-112`；死键在 `default-config.yaml:175-177` | 源码核对 |

## 全局协议候选清单（P1 检查项）

| 候选全局协议 | 现状问题 | 处置方向 | 承载 |
|---|---|---|---|
| 状态码与错误码统一管理 | REST `error_code`、MCP 错误文本、Mesh `MeshErrorCode`、quality `ERROR_*`、memory 状态字符串各自定义 | G 定义命名空间化错误码注册表与 HTTP 状态映射，字符串值稳定、message 不绑定 | P1，P3/P6/P7 引用 |
| 响应信封 | REST 返回 `{ok,...}`、裸对象、`X-Trace-Id` 头混用 | 定义统一响应信封与 SSE/流式例外，全部 REST 契约引用 | P1，P3 |
| 分页/游标/截断协议 | `limit`、`truncated`、`next_cursor` 字段名与语义分散 | 定义分页请求/响应字段、截断标记与续跑语义 | P1，P5/P7 |
| 时间与时区 | naive 本地时间经 `forgetting.as_utc`、epoch 秒 `startedAt`、UTC ISO8601 混用 | 协议统一 UTC RFC3339 毫秒；边界转换规则写入 | P1，P5/P7 |
| ID 与引用规范 | uuid4/hex、`node_id`/`episode_id`/`trace_id`/`message_id` 规则不一 | 定义各 ID 格式、生成方与引用方式 | P1，P3/P7 |
| 配置优先级与空值语义 | env 优先、YAML 回退、0/空/null 语义各处注释说明 | 优先级链与空值规则写入 config schema 与全局协议 | P1，P2 |
| 并发、锁与原子写约定 | flock、temp+replace、copy-verify-delete、Qdrant 独占锁各自实现 | 统一锁/原子写/快照一致性约定及超时行为 | P1，P5/P8 |
| 版本与协议协商 | 仅 `graph.json` 有版本字段；其余契约无版本，不支持协商 | 统一 `contract_version`、兼容判定与不兼容行为 | P0/P1 |
| 命名与序列化约定 | Python snake_case、Swift CodingKeys 手写、布尔默认值不一致 | 统一 JSON 字段命名、空值省略规则与编码 | P1，P3 |
| 日志与 trace 传播 | `trace_id` 未贯穿 HTTP/MCP，日志字段与路径分离 | 定义 trace 传播头/字段与日志 JSON 字段 | P1，P7 |
| 健康与就绪状态 | `/health` 仅 2xx，无 degraded/ready 语义 | 定义状态枚举与降级原因字段 | P1，P4/P7 |
| 鉴权与边界访问 | 本机免鉴权、非回环 Bearer，规则散落 | 定义默认拒绝与边界访问约定 | P1，P7 |

## 取舍

| 决策 | 代价 | 什么证据会让我改主意 |
|---|---|---|
| 契约由 G 单源导出、U 消费 | U 侧校验脚本要跟随 G 导出格式 | 出现 U 侧必须反向约束 G 的场景（应通过需求变更而非反向契约解决） |
| 全局协议先定再写域契约 | 前期增加一轮盘点与用户确认 | 用户要求先出域契约、全局协议后补 |
| 契约拆分多个 json 文件（按域） | 文件数增加、导出器需维护 registry | 单文件可覆盖且导出逻辑明显简化，或契约数 > 20 导致维护成本上升 |
| 每个小计划后用户检查 | 交付周期拉长 | 用户明确改为批量检查 |
| 死键/死架构直接移除而非保留开关 | 旧配置若仍被用户改写会静默失效 | 发现真实用户配置或外部脚本仍依赖该键 |
| Qdrant 随迁移包快照（gateway 提供快照/恢复接口与身份校验） | 迁移包变大、导出耗时增加，需处理本地 Qdrant 独占锁 | 出现不可接受的导出体积/耗时，或用户要求增量快照 |
| 零散逻辑按组收口集中到单一模块 | 短期改动面大、需逐个回归 | 某组收口引入行为变化风险高于收益时，保留组内独立并记录原因 |

## 交付分档

| 阶段 | 范围 | 交付标准 |
|---|---|---|
| MVP | P0-P3 | 契约框架与门禁、全局协议、配置 schema、REST 与 MCP 工具目录可导出校验，旧漂移面阻断 |
| 完整版 | P4-P7 | 进程间/运行时、记忆生命周期与 Qdrant 迁移、Proxy/质量/摘要、Mesh/提示词/调度全部契约化 |
| 增强 | P8-P9 | 零散逻辑按组合并、三专项收口、全量回归、文档与漂移门最终固定 |

## 存储与迁移

| 场景 | 行为 |
|---|---|
| 首次运行（无数据文件） | 无新增业务数据文件；契约仅新增 `contracts/*.json`（含 `conventions.json`）与 manifest |
| 有旧格式数据 | 旧配置缺新键按 schema 默认值；旧 `data.json` 无 schema_version 视为版本 0 并按 1 处理，不删旧文件；Qdrant 目录随 `data.json` 声明纳入迁移快照，导入校验 collection 名称与 embedder 身份，不符合则拒绝并提示重建入口 |
| 数据文件解码失败 | 契约解析失败立即失败并输出文件名与字段路径；`memory_graph.sqlite` 迁移失败先隔离备份再抛错（沿用 G 现有行为）；Qdrant 快照校验失败或点数不一致时拒绝导入并保留原目录 |
| 旧版本程序写回 | 旧 U 不认识新契约字段时忽略；旧 G 不认识新导出字段时忽略；P0 起取消旧 `.utility` 与过期兼容分支 |
| 旧版本读到新数据 | 契约新增字段只增不改；删除字段须提升 `schema_version` 且在 U 侧校验报错并提示升级；恢复操作为 `git checkout -- contracts/ Sources/Gateway/` 后重新打包；Qdrant 目录恢复执行 `mv <backup_qdrant> ~/.config/utility/data/qdrant` 并还原 `mcp.qdrantPath` |

## 性能与资源预算

| 项 | 上限 | 超限行为 | 超限后续跑与完整性 | 验收基线 |
|---|---|---|---|---|
| 单契约文件 | 256 KB | 构建/导出失败并报文件名 | 按域拆分文件，不截断 | 最大契约 < 256 KB |
| 全量契约导出 | 1 s | 导出失败并保留原文件 | 按契约 registry 分项导出，失败项列出继续其余项 | G 本机导出耗时 < 1 s |
| U 侧消费校验 | 5 s | 校验失败退出码 1 | 按契约文件逐项校验并汇总全部违规项 | `run-tests.sh` 校验收敛在 5 s 内 |
| MCP 工具目录 | 200 工具 | 导出失败提示超限 | 分域导出（memory/graph/mesh 等） | 导出数 = 实际注册工具数 |
| 记忆快照导出/导入 | 单次 5 GB 或 300 s | 中止并报告未完成项，不删除已有数据 | 按 collection 分批 scroll 写分片与清单，记录游标可续跑并校验点数/payload 数 | 50 MB 数据集导出 < 60 s，导入点数与清单一致 |

## 文件结构

| 文件 | 动作 | 职责 |
|---|---|---|
| `G/src/agent_gateway/cli/contracts.py` | 修改 | 契约 registry、统一 `contract_version`、新增各域与全局协议导出 |
| `G/contracts/conventions.json` | 新增 | 全局协议：错误码/状态码、信封、分页、时间、ID、版本、配置优先级等 |
| `G/src/agent_gateway/core/conventions.py` | 新建 | 全局协议常量与校验辅助的单入口 |
| `G/contracts/*.json` | 新增/修改 | 由导出器生成的权威域契约与 manifest |
| `G/tests/test_contracts_sync.py` | 新建 | 导出结果与已提交 `contracts/` 一致性门禁 |
| `G/tests/test_no_host_coupling.py` | 修改 | 扩展不得读取 U 副本/宿主配置 |
| `G/src/agent_gateway/services/memory/snapshot.py` | 新建 | Qdrant 集合快照导出/导入与身份校验 |
| `G/src/agent_gateway/services/mcp/server.py` | 修改 | 记忆快照/恢复端点与调度状态端点 |
| `U/scripts/check-contracts.py` | 新建 | U 侧统一消费者校验入口（含 conventions.json） |
| `U/scripts/check-*.py` | 修改/合并 | 复用统一校验模块，保留原有独立命令兼容 |
| `U/scripts/package-utility.sh` | 修改 | 导出后统一消费者校验与 prompts 哈希校验 |
| `U/Sources/Core/ProtocolConventions.swift` | 新增 | 由 conventions 契约校验/生成的协议常量与错误码 |
| `U/Sources/Core/GatewayConfigWriter.swift` | 修改 | 按 config schema 写入/校验，search 改由模型序列化 |
| `U/Sources/Core/ConfigTypes.swift` | 修改 | 删除死键与按契约更新 |
| `U/Sources/Core/Constants.swift` | 修改 | 契约生成的入口/环境/端口常量消费 |
| `U/Sources/Core/Archive/ArchiveScope.swift` | 修改 | Qdrant 目录纳入归档范围并校验快照清单 |
| `U/Sources/App/Setup/SetupModel.swift` | 修改 | Qdrant 导入路径与校验 |
| `U/Sources/MCP/MCPClient.swift`、`TokenProxyManager.swift` | 修改 | 按 REST 契约与全局错误码校验 |
| `U/Sources/Workspace/Mesh/MeshClient.swift`、`MeshAgentState.swift` | 修改 | 按 mesh 契约校验模型 |
| `U/Sources/Scanner/Graph/GraphProtocol.swift`、`ScannerConfig.swift` | 修改 | 按 graph 协议与项目配置契约校验 |
| `U/Sources/Core/GatewayResources.swift` | 修改 | 契约路径解析与版本检查 |
| `U/.claude/CLAUDE.md`、`U/README*.md`、`U/AGENTS.md`、`U/.claude/docs/architecture/*` | 修改 | 文档整理与权限边界 |
| `G/CLAUDE.md`、`G/README*.md` | 修改 | 协议权威文档与清理说明 |

## 依赖图

```mermaid
flowchart TD
    P0[P0 契约框架与门禁] --> P1[P1 全局协议]
    P0 --> P3[P3 REST 与 MCP 工具目录]
    P1 --> P2[P2 配置 schema 与死键清理]
    P1 --> P3
    P2 --> P5[P5 记忆生命周期、Qdrant 迁移与检索契约]
    P3 --> P4[P4 进程间与运行时协议]
    P3 --> P6[P6 Token Proxy / 质量 / 摘要]
    P3 --> P7[P7 Mesh / 提示词 / 调度可观测]
    P4 --> P7
    P4 --> P8[P8 零散逻辑按组合并]
    P5 --> P8
    P6 --> P8
    P7 --> P8
    P8 --> P9[P9 三专项收口与全量回归]
```

## 小计划索引

| 小计划 | 范围 | 交付物 | 用户检查门 |
|---|---|---|---|
| P0 | 契约框架、统一导出、gateway 自检、utility 统一消费校验、env.json 校验、旧目录与过期兼容扫描清单 | 新校验门 + 现有测试不降级 | 检查门 A：全绿且漂移演练被拦截 |
| P1 | 全局协议盘点与定义：错误码/状态码、信封、分页、时间、ID、版本、配置优先级、并发锁、命名、日志、健康、鉴权 | 全局协议评估表 + `conventions.json` + 双端常量入口 | 检查门 B：全局协议评估与 `conventions.json` 校验通过 |
| P2 | 配置 schema 导出、host 写入器/读取器校验、死键与过期实现清理 | `config.json` 契约、死键移除、search/selfManaged 收敛 | 检查门 C：覆盖 100%、死键归零 |
| P3 | REST 路由/响应/错误码与 MCP 工具目录契约、U 侧消费 | `api.json`、`tools.json` | 检查门 D：两端字段与错误码一致 |
| P4 | graphIndexer JSONL、`.agent-gateway/config.json`、runtime 状态、runtime 版本元数据 | `graph-protocol.json`、`runtime.json` | 检查门 E：协议演练与启动检查通过 |
| P5 | 记忆生命周期/检索契约、Qdrant 纳入数据契约与迁移快照、data.json schema 版本与迁移注册表、调度状态接口 | `memory.json`、扩展 `data.json`、Qdrant 快照 | 检查门 F：迁移演练（含 Qdrant 导出/导入/校验）与生命周期接口通过 |
| P6 | Proxy 路由/usage/配置 schema、quality 错误码/响应、summarize 产物/账本/状态、prompts 哈希 | `proxy.json`、`quality.json`、`summarize.json` | 检查门 G：校验与打包通过 |
| P7 | Mesh 契约、提示词覆盖/LLM 请求/locales、调度与 trace 契约 | `mesh.json`、扩展 `prompts.json`/`api.json` | 检查门 H：Mesh 与提示词校验通过 |
| P8 | 零散逻辑按组合并：配置、路径/端口、进程服务、枚举错误码、调度、日志、契约门禁、传输、存储归档 | 分组清单关闭、每组唯一入口 | 检查门 I：按组回归通过 |
| P9 | 重复合并总收口、死代码死架构、文档整理三专项收口与全量回归 | 三专项清单关闭、两仓回归全绿 | 检查门 J：总验收（待用户 L3 项单列） |

## 三专项清单

### 重复逻辑与内容合并

| 重复项 | 现状位置 | 合并做法（唯一来源） | 小计划 |
|---|---|---|---|
| 契约校验脚本的 Swift 源码解析与加载逻辑 | `U/scripts/check-{gateway-entries,graph-contract,data-contract,prompts-contract}.py` | G 导出结构化契约，U 合并到 `check-contracts.py` 统一校验器，原脚本保留薄入口 | P0 |
| 跨语言 env 名单与注入字面量 | `G/src/agent_gateway/cli/contracts.py` 扫描 vs `U/Sources/Core/Constants.swift`、`PythonScriptRunner.swift` | G 导出 env schema，U 常量由契约校验覆盖；消除重复列表 | P0 |
| 全局状态码/错误码字面量 | REST `error_code`、`MeshErrorCode`、quality `ERROR_*`、memory 状态与 U 手写字符串 | G 在 `conventions.json` 定义注册表，双端只用统一常量 | P1 |
| `agent-gateway.yaml` 配置映射与默认值 | `U/GatewayConfigWriter.swift` vs `G/core/config.py:_YAML_FALLBACKS` vs `U/ConfigTypes.swift` | G 导出 config schema（键/类型/默认/env 映射），两端只消费 | P2 |
| `search` 配置写入源与旧配置读取 | `U/GatewayConfigWriter.swift:41,72-77` 读旧 config.yaml vs `U/ConfigTypes.swift:44,71` | 直接由 `SearchConfig` 模型序列化写入 `agent-gateway.yaml`，删除 `legacySearch()` | P2 |
| 工具目录与参数默认值 | `U/SettingsOptions.swift` vs `G/services/mcp/server_tool_schema.py` | G 导出 `tools.json`，U 用它校验设置项 | P3 |
| REST 响应模型与错误码 | `U/MCPClient.swift`、`TokenProxyManager.swift` vs `G/services/mcp/server_rest.py`、`server.py`、`token_proxy.py` | G 导出 `api.json`（引用 `conventions.json`），U 消费校验 | P3 |
| 图索引协议与项目扫描默认规则 | `U/GraphProtocol.swift`、`ScannerConfig.swift` vs `G/services/graph/indexer.py`、`project_scan.py` | G 导出 `graph-protocol.json` 与项目配置 schema，U 只读 | P4 |
| 端口基值/服务名/health 路径 | `U/PortProbe.swift` vs `G/cli/minod.py`、`core/daemon.py` | 收进 `runtime.json` 单源 | P4 |
| 记忆生命周期规则文本 | `U/CLAUDE.md`、`U/.claude/docs/architecture/memory-brain.md` 复写 vs `G` 实现与文档 | G 文档与 `memory.json` 为权威，U 改为链接与宿主适配说明 | P5/P9 |
| quality 错误码/分类与 RSS filterTypes | `U/Sources/Core/ConfigTypes.swift:774-793` 自由列表、`RSSDigestService.swift:471-511` vs `G/services/quality/types.py`、`config.py` | `quality.json` 导出错误码/分类/可接受类型并引用全局错误码，U 校验请求与响应 | P6 |
| 提示词副本 | `G/src/agent_gateway/prompts` vs `U/Sources/Gateway/prompts` | 打包复制保留，`prompts.json` 加哈希校验，不手工双维护 | P6 |
| Mesh 模型与错误码 | `U/MeshClient.swift` vs `G/services/mesh/models.py` | G 导出 `mesh.json`（错误码引用全局注册表），U 校验模型 | P7 |
| 调度状态与日志字段 | `U/TaskScheduler`、`U/Log.swift` vs `G` 各调度器与日志 | G 定义状态/字段契约（引用全局日志与 trace 约定），U 消费 | P7 |
| P8 分组级零散逻辑 | 见「零散逻辑按组收口清单」 | 每组收口到单一模块/唯一入口 | P8 |
| `check_overfitting.py` 两仓副本 | `U/scripts/check-overfitting.py`、`G/scripts/check_overfitting.py`（非种子资产且已分叉） | 本期两仓保留、同步规则与样例并记录差异；种子化经 services 另行派发 | P9 |

### 死代码死架构去除

| 项 | 证据 | 处置 | 小计划 |
|---|---|---|---|
| 宿主死配置键 `mcp.hotRetentionDays`、`mcp.archiveDays` | `U/ConfigTypes.swift:200-255`、`U/SettingsCatalog.swift:55-56`、`SettingsMCPView.swift:85-90`、`U/Sources/Resources/default-config.yaml:175-177`；G 无读取点 | 从类型/设置页/l10n/检查命令/文档移除 | P2 |
| `.utility` 旧目录兼容 | `U/Sources/CLI/FileWatcher.swift:133`、`U/Scanner/ScannerConfig.swift:43`、`G/services/graph/analysis.py:26` | 删除兼容列表与白名单，仅保留 `.agent-gateway` | P4 |
| `Sources/Gateway` 手工漂移入口 | `U/scripts/package-utility.sh:31-36`、`G/contracts/` 无导出 diff | 由导出器 + 自检门替代手工维护 | P0 |
| 提交的快照说明与生成物分工 | `Sources/Gateway/README.md`、`data.json`、`graph.json` 被跟踪，其余生成且 gitignore | 生成物不手改；说明归 G 文档 | P9 |
| 过时兼容分支/注释（`.utility/`、旧 `config.yaml` 说明、过期 `selfManaged` 注释） | 两仓扫描（P0 产出清单） | 逐条确认后移入废纸篓备份并删除引用 | P9 |
| `G/Sources/Gateway` 开发态 sibling 源码树捷径 | `U/Sources/Core/GatewayResources.swift:9-13,49-54,114-118` | P4 评估后统一走 wheel/打包资源；若保留开发态需列入契约并标注仅开发 | P4/P9 |

### 文档整理

| 文档 | 现状 | 处置 | 小计划 |
|---|---|---|---|
| `U/.claude/CLAUDE.md` 中的 gateway 内部规则（记忆生命周期、工具描述口径等） | 大量抄写 G 内部实现细节 | 保留宿主契约与不变量，内部规则改为指向 G 文档与 `memory.json` 等契约 | P5/P9 |
| `U/.claude/docs/architecture/*.md` | 部分描述旧 `.utility`/旧 `config.yaml`/旧 pin 行为 | 按实际契约与清理结果更新，删除过期段 | P9 |
| `G/CLAUDE.md`、`G/README*.md` | 未声明完整契约族、全局协议与导出/校验命令 | 增加契约清单、`contract_version`、`conventions.json`、导出与自检命令 | P0/P9 |
| `U/README*.md`、`U/AGENTS.md` 配置表 | 手写配置表，死键仍在 | 由 config schema 校验覆盖并同步删除死键 | P2/P9 |
| 新增契约与全局协议说明（两仓各一处） | 无集中说明 | G 侧建契约/全局协议权威说明；U 侧建消费者校验说明 | P0/P9 |

## 零散逻辑按组收口清单（P8）

| 组 | 现状散落 | 收口目标 | 验收 |
|---|---|---|---|
| 配置读取与默认值 | G `core/config.py` 的 `raw`/`yaml_value`/`_YAML_FALLBACKS` 与各处直读；U `ConfigManager`/`GatewayConfigWriter`/`PythonScriptRunner` 环境拼装 | G 侧统一 `core/config` 取值入口并覆盖 schema 登记；U 侧统一环境/配置投影入口 | 每组只剩一处入口，契约校验通过 |
| 路径与运行时常量 | U `AppPaths`/`Constants`/`PythonScriptRunner.venvDir`/`PortProbe`/`GatewayResources`；G `core/paths.py` 与散落默认路径 | 路径/端口/服务名/health 收敛到各自 runtime 入口并由 `runtime.json` 校验 | 搜索无重复字面量，启动检查通过 |
| 进程与服务管理 | U `MCPProcessManager`/`TokenProxyManager`/`PythonDaemon`/`PortProbe`；G `core/daemon.py`/`cli/minod.py` | 收敛启动/探测/状态文件读写为各自单入口 | 双端启动/健康/状态文件测试通过 |
| 枚举与错误码 | G `memory_lifecycle.py`/`archive.py`/`quality/types.py`/`mesh/models.py`；U 手写字符串与模型 | 值由 `conventions.json` 与域契约导出，代码只引用统一常量 | 枚举/错误码契约测试通过 |
| 调度任务 | U `TaskScheduler`/`TaskExecutor`/`TaskStateDB` 与内部任务注册；G `archive_scheduler`/`consolidation_scheduler` 等 | 各自收敛到单调度模块，状态经契约接口暴露 | 调度状态接口与回归通过 |
| 日志与 trace | U `Log.swift`/散落 `debugLog`；G `core/log_utils.py` 与各模块 logger | 统一日志字段与 trace 传递入口（按全局协议） | 日志字段契约测试通过 |
| 契约生成与校验门禁 | G `cli/contracts.py` 与测试、U 多个 `scripts/check-*.py` 与打包 | 各自收口为单 registry/单校验入口 | 导出 diff 与消费校验通过 |
| 传输客户端 | U `HTTP`/`MCPClient`/`MeshClient`/`TokenProxyManager`；G mesh transport/rest | 请求构造、超时、错误映射按组收口（共享全局信封与错误码） | REST/Mesh 契约测试通过 |
| 存储与归档 | G `memory/store`/`hot`/`archive`/`lifecycle` 与快照；U `ArchiveScope`/`ConfigArchive`/`SetupModel` | 读写与快照入口按组收口，Qdrant 纳入契约 | 迁移与归档 roundtrip 测试通过 |

## 检查点（用户检查门）

- 检查门 A（P0 后）：`G` 自检与全量测试通过、`U` `run-tests.sh` 通过、env.json 校验生效、漂移演练被拦截。
- 检查门 B（P1 后）：全局协议评估表经确认、`conventions.json` 导出与双端常量校验通过，状态码/错误码注册表生效。
- 检查门 C（P2 后）：config schema 覆盖 100%、死键移除、search/selfManaged 收敛、`e2e-settings.sh` 与 `run-tests.sh` 通过。
- 检查门 D（P3 后）：`api.json`/`tools.json` 生成且引用全局协议，U 校验通过。
- 检查门 E（P4 后）：图协议/运行时/项目配置契约校验与启动检查通过。
- 检查门 F（P5 后）：记忆生命周期契约、data.json 扩展、Qdrant 快照导出/导入/校验与迁移演练通过。
- 检查门 G（P6 后）：Proxy/质量/摘要契约与打包校验通过。
- 检查门 H（P7 后）：Mesh/提示词/调度契约校验通过。
- 检查门 I（P8 后）：九组零散逻辑收口完成，按组回归通过。
- 检查门 J（P9 后）：三专项清单全部关闭、两仓全量回归与打包 L2 通过；L3 待验项单列。

## 未覆盖输入类

| 输入或条件 | 期望行为 | 对应小计划 |
|---|---|---|
| 契约文件缺失或 JSON 损坏 | 校验失败并列文件名与路径，不静默跳过 | P0 |
| 契约 `contract_version` 高于 utility 支持 | 失败提示升级，不继续运行 | P0/P1 |
| 未在 `conventions.json` 注册的错误码 | 导出/校验失败并报告来源 | P1 |
| 响应信封或分页字段缺标准成员 | 域契约校验失败 | P1/P3 |
| 新增配置键未登记 schema | gateway 自检失败 | P2 |
| 设置页写入契约外键 | 校验报错并拒绝保存 | P2 |
| 未知 MCP 工具/参数写入 toolDefaults | U 校验报错 | P3 |
| 图索引消息缺字段/未知 `reason` | U 解码失败并记录 | P4 |
| 迁移包缺 Qdrant 目录或快照清单 | 导入失败并报告缺失项，不按空集合继续 | P5 |
| Qdrant embedder 维度/模型身份不符 | 拒绝导入并保留原目录，提示重嵌入入口（不丢正文） | P5 |
| 快照导出遇到 Qdrant 锁冲突/超时 | 中止并保留已完成分片与游标，提示续跑 | P5 |
| 旧数据缺 schema_version | 按版本 0 兼容读取并记录 | P5 |

## 风险与回滚

| 风险 | 影响 | 缓解 | 回滚 |
|---|---|---|---|
| 全局协议收得过宽，误把域内约定上升为全局 | 中 | 先出评估表逐项判定并过用户检查门 B，只收真正跨域稳定的约定 | 删除 `conventions.json` 条目与对应校验，恢复 `git checkout -- contracts/ Sources/ scripts/` |
| 契约拆分过多导致维护膨胀 | 中 | 按域合并、manifest 统一登记 | 删除新增 contracts 与校验调用，恢复 `git checkout -- contracts/ Sources/Gateway/ scripts/` 并重打包 |
| U 侧校验误伤现有配置（死键/未知键） | 中 | P2 先列覆盖清单，用户检查门确认后再拒绝 | 改回校验为报告态并恢复 `git checkout -- Sources/ scripts/` |
| 删除死键或收敛 search/selfManaged 后行为变化 | 高 | P2 逐项核对调用方并保留检查门 | 从废纸篓恢复备份文件并还原对应提交 |
| Qdrant 快照与运行中进程锁冲突 | 高 | 由 G 提供进程内快照/恢复接口，分批 scroll 记录游标；导出前校验清单 | 中止快照保留原 Qdrant 目录；恢复 `git checkout -- Sources/ scripts/` 并重启 MCP 服务 |
| 零散逻辑按组合并引入回归 | 中 | 每组独立验收、先补测试再合并、逐组提交检查门 | 按组还原对应改动文件并以 `git checkout -- <files>` 恢复 |
| 调度/生命周期 REST 扩展影响运行中服务 | 中 | 仅新增只读状态端点，不改现有行为 | 回退新增路由文件改动并重启 gateway |

## 开放问题

- 无。已按 2026-12-21 核对结论修正假设与任务（Qdrant 权威源数据随迁移快照、selfManaged/legacySearch 非死代码、overfitting 非种子资产、移除 RSSFilterType 错误引用），并新增 P1 全局协议小计划。

## 批准记录

- 状态：已批准执行 P0
- 批准人：用户
- 批准时间：2026-12-21（指示「开始第一个小任务吧」）
