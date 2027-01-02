# 研究与资产盘点

查询时间：2026-10-29（本机命令与仓库事实，未做网络检索）
查询日期：2026-10-29

## 版本基线

| 依赖 | 声明 | 来源 | 采纳理由 |
| --- | --- | --- | --- |
| SwiftPM tools | 5.9 | `Package.swift:1` | 既有事实，不改动 |
| macOS 部署目标 | 14.0 | `Package.swift:6` | 既有事实 |
| Yams | from 5.1.0 | `Package.swift:8` | 配置 YAML 解析 |
| GRDB.swift | from 7.0.0 | `Package.swift:9` | SQLite 本地存储 |
| swift-argument-parser | from 1.5.0 | `Package.swift:10` | CLI 子命令 |
| SwiftTerm | from 1.99.1 | `Package.swift:11` | 终端视图 |
| tmux | 3.8 | `tmux -V` | 终端后端唯一依赖 |
| Swift | 6.4 | `swift --version` | 本机工具链 |

## 实践清单

| 实践 | 采纳 | 映射 |
| --- | --- | --- |
| 构建门 `swift build` | 采纳 | `verify.build`，CI 缺失时的唯一编译门 |
| 本地验证 `scripts/run-tests.sh` | 采纳 | `verify.test`（examples parity、i18n 契约、gateway entries） |
| 打包 `scripts/package-utility.sh` | 采纳 | `verify.run`，产物装到 `/Applications` |
| 格式化 | 采纳 | `xcrun swift-format`（Xcode 27 内置），配置见 `.swift-format` |
| 静态检查 | 拒绝 | swiftlint 未安装，`swift-format lint` 作为最低门 |
| 远程 CI | 拒绝 | 仓库无 workflow；本地验证替代 |
| 证据分级（TST-07） | 采纳 | 写入 `.agent/rules/testing.md` 与 `lessons.md` |

## Agent 资产盘点

| 资产 | 位置 | 结论 |
| --- | --- | --- |
| 启动契约 | `CLAUDE.md` | 已存在且内容完整，**不覆盖**；仅追加基座索引 |
| 项目规则 | `.claude/rules/*.md`（code-language、internal-task-registration、no-personal-path-fallbacks、verification-before-completion） | 采纳，保留原样；与种子 testing/engineering 规则互补 |
| 技能 | 无 | 本次生成 `build` / `hunt` / `review` / `learn` / `upgrade` |
| 记忆 | 外部 demo-mcp MCP | 采纳为辅助；`.agent/` 文件保证无 MCP 时可恢复 |
| 待生长 | UI 自动化入口、格式化工具、CI | 上下文未定，登记不生成 |

## 与种子默认值的差异

| 项 | 种子默认 | 项目取值 | 理由 |
| --- | --- | --- | --- |
| `quality.test_level` | standard | basic | 无单测 target，以脚本化 SMOKE 为主 |
| `delivery.ci` | github-actions（按 repo_host） | none | 本机私有仓，无远程流水线 |
| `delivery.deploy_target` | 按 type 推荐 | none | 本地打包安装，不走上架/云端 |
| `quality.format/lint` | 按语言推荐 | none | 工具未安装，不生成不可执行的门 |

## Agent 记忆工程框架调研（2026-12-18）

本文回答「当前成熟 Agent 记忆框架在工程上怎么实现、对我方基于 agent-gateway 的记忆神经网 v6 有什么可借鉴」。资料来自用户提供的知乎回答全文、各项目 GitHub README 与目录（2026-12-18 实抓）。本文只记录调研结论，未改代码，后续推进需另行确认优先级与发起计划。

### 框架实现对照

| 项目 | 核心机制 | 仓库形态 | 采纳结论 |
| --- | --- | --- | --- |
| Mem0 | user/session/agent 三级作用域；2026-04 新算法改为一次性 ADD-only 抽取、entity linking、semantic + BM25 + entity 多信号检索 | `mem0/memory/main.py` 单 `Memory` 类加向量库/图库/LLM/embedder 适配器；我方已依赖 `mem0ai>=2.2,<3.0` | 已在用，参考多信号融合与开源评测基准 |
| Graphiti / Zep | 时序知识图谱：事实带 valid_at/invalid_at 有效期，可回溯 episode 原始数据，混合检索可挂 cross_encoder | `graphiti_core/` 分 nodes/edges/episodes/driver/search；`add_episode` 用 LLM 抽取、去重、失效旧边 | 借鉴事实有效期与历史 as-of 查询 |
| Letta（原 MemGPT） | OS 分层内存：core / recall / archival，Agent 用工具自改 core memory | 现源码为 `letta-ai/letta-code`（TS harness），原 Python 服务器在 archive 分支 | 借鉴常驻核心画像块 |
| A-MEM | Zettelkasten 笔记网络，写入时自动链接并演化旧笔记 | 论文级 Python 实现，工程化弱 | 不采纳 |
| MemOS | MemCube 三态：KV-cache / 文本 / LoRA 参数记忆统一调度 | 研究阶段 | 不采纳 |
| Fabulabot | State 状态机（`state_ops` + `expected_state_version` 乐观锁、409 冲突）、Append-only Events（`external_event_id` 幂等）、Memory 强制 `evidence_excerpt`、5 个 Streamable HTTP MCP 工具 | 公开仓库 `Fabulabot/Fabulabot` 仅含白皮书、MCP 规范与 payload 示例，服务端闭源 | 借鉴任务状态版本锁与写入证据门禁，不引入云端服务 |
| opencode | 本地 SQLite 会话持久化 + 上下文自动压缩 + `AGENTS.md` 规则注入 | 客户端自身实现，不是独立框架 | 无需采纳 |

### 与我方现状的差距

我方能力集中在 agent-gateway 的 `services/memory/`（架构见 [memory-brain.md](../.claude/docs/architecture/memory-brain.md)）：`memory_nodes` hot/cold → 神经元分组 → 每日建边（余弦门槛 0.62 + LLM 复核 + 桥接）→ CSR `GraphIndex` 扩散；FSRS-lite 遗忘与日重放；v6 锚点/实体别名/事实边（`category`/`slot`/`polarity`/`confidence`）与实体归并审计；recall 词面兜底 + 语义臂 + reranker + 锚点预算注入；热层使用 `mem0ai` + Qdrant。

真实缺口不在记忆结构，而在跨会话/跨工具的「当前生效状态」与写入门禁：

- 进度依赖 `.agent/status.md` 等文件与记忆自维护，多窗口或多 Agent 并发写没有版本校验，可能静默覆盖。
- `remember` 不强制证据；仅事实边有 `metadata.evidence` 幂等与 recall 注入过滤。
- 缺统一的任务事件时间线，复杂接力只能靠可改写的状态文件。

### 可推进事项（归属 agent-gateway 仓）

- 任务/工作流状态版本锁：显式操作加 `expected_version` 校验，冲突拒绝并要求重读，覆盖 Agent Mesh 多 Agent 并发场景。优先级最高。
- 写入证据门禁：决策与验证类 `remember` 要求 `source_files` 或证据摘录，延续事实边的证据幂等机制。
- 常驻核心画像块：评估高置信 personal 事实常驻提示块与当前 recall 预算注入的取舍。
- 事实有效期与历史查询：单值 slot 关闭旧边时保留有效期窗口，支持按时间点查询，需 v7 迁移与备份方案。
- 标准化评测：接入 LongMemEval / LoCoMo / BEAM 公开基准切片，补齐关联臂 before/after 对比。
- 三级紧凑检索：工作区/工作流级先紧凑搜索再精查，降低多工作区场景 token 消耗。

### 明确不采纳

- Letta 的 OS 分页式三层内存：现有 hot/cold + 神经元已覆盖。
- MemOS 参数记忆（LoRA）：本地桌面单用户场景不适用。
- Fabulabot 云托管、OAuth 2.1、多租户隔离：本地单机数据不外发，且本仓禁止新增服务端；其服务端亦闭源。
- opencode 的会话压缩与 SQLite 会话持久化：属客户端能力，不在我方职责内。

### 参考

- [知乎问题：关于 Agent 的记忆问题，目前有哪些成熟的工程落地框架？](https://www.zhihu.com/question/2046338534554989914/answer/2117025166358229476)
- [Fabulabot 公开仓库](https://github.com/Fabulabot/Fabulabot)
- [Mem0](https://github.com/mem0ai/mem0)
- [Graphiti](https://github.com/getzep/graphiti)
- [Letta](https://github.com/letta-ai/letta)

---

## 记忆/检索分层重构调研（2026-12-30）

本文回答「记忆与检索如何做到分层可替换、企业存储如何改造，以及 wiki 文件记忆、睡眠启发、Memorilla 的取舍与推进顺序」。调研覆盖 `utility` 与 `agent-gateway` 两仓源码、官方文档及外部资料。

### 结论

先做「领域契约 + scope/ACL + 端口/适配器」，再做企业存储；wiki、睡眠式巩固、Memorilla 都往后排。统一协议应统一在服务语义和领域端口上，不存在一种能同时适配 SQLite、Qdrant、对象存储和向量库的「通用数据库协议」。

### 先纠正两个事实

**事实一：gateway 现在不是「完全使用 SQLite」。** 现有组合是：

| 层 | 实际存储 | 现状 |
| --- | --- | --- |
| 热层 | mem0 + Qdrant | 向量与正文在 Qdrant，mem0 只是访问层 |
| 冷层 / 归档层 | Qdrant 独立集合 | 向量主存储 |
| 记忆图 / 关系 | `memory_graph.sqlite` | 节点、边、神经元、锚点、事实、作用域 |
| 队列 / 状态 | `memory_sync.sqlite`、`cold_sync.sqlite`、`scheduler_state.sqlite` | outbox、扫描、租约、调度状态 |
| 用量 / 质量 / 项目图 | `token_usage.sqlite`、`tool_output.sqlite`、`quality.sqlite`、项目 `graph.sqlite` | 各自独立 SQLite |
| 笔记 / 规则 | Markdown 文件 | `notes/`、`Extracts/`、`MCP/Rules` |

证据见 `agent-gateway/src/agent_gateway/core/storage.py:174` 的数据文件清单、`docs/zh/guides/memory.md` 的分层说明，以及 `services/memory/runtime.py:200-225` 的 Qdrant 客户端。

**事实二：检索已经有「半套分层」，但存储层没有真正做到可插拔。**

- `services/retrieval/pipeline.py` 已有 `Pipeline`、`Stage`、arms、fusion、gate、expander、reranker 的组合骨架。
- 但 `MemoryService._build_recall_pipeline`（`services/memory/service.py:1173-1260`）直接 new 出 `HotMemoryArm`、`ColdMemoryArm`、`LexicalMemoryArm`、`NotesArm`，融合和门控也是具体类。
- 多个 retrieval arm 直接连 SQLite / Qdrant：例如 `arms/recall.py:129` 直接拼 `memory_graph.sqlite` 路径，`arms/lexical.py`、`arms/semantic.py` 直接接收 `db_path`。
- 热层配置固定为 `provider: qdrant` 和 `provider: fastembed`（`services/memory/hot.py:299-320`）；嵌入是 `fastembed.TextEmbedding`（`core/embedder.py`），重排是固定的 `CrossEncoderReranker`。
- 笔记层 `NotesArm` 每次查询 `os.walk` 整个笔记目录（`services/retrieval/arms/recall.py:577-677`），没有索引、版本、页面级权限。

企业化的真正阻碍不是「只有 SQLite」：

1. 本地 SQLite 文件 + 本地 Qdrant 目录：单写者、锁文件、无法多节点共享。
2. 大量业务逻辑直接写 SQL、直接调用 Qdrant、直接依赖 mem0 的 payload 结构。
3. scope/tenant 过滤散落在 SQL、Qdrant payload、笔记目录三条路径上。
4. 嵌入、重排、热层实现都不是端口，换模型或换后端会牵动业务服务。
5. utility 宿主编死了网关文件名和 Qdrant 快照格式：`Sources/Core/GatewayDomainContracts.swift:54-65`、`Sources/Core/Archive/ArchiveScope.swift:64-95`、`Sources/Core/Archive/MemorySnapshot.swift`。一旦换后端，宿主的备份、导入导出、路径改写全部失效。

### 真正意图

从既有要求与本次目标看，要做的不是「把 SQLite 换成 Postgres」这么窄，而是：

- **分层可配置**：企业 / 部门 / 团队 / 个人可以嵌套，层级不固定。
- **网络与神经元是视角，不是物理分库**：从个人看，个人是网络、事实簇是神经元；从部门看，部门是网络、个人是神经元。
- **沉淀也分层**：泛化规则可以作为全局记录，按作用域和需要选择；不是只有个人记忆。
- **检索有三种边界**：严格个人、按授权（无状态）、全局（由企业网关做过滤鉴权）。
- **多用户身份隔离**：`self`、锚点、画像必须按用户隔离。
- **个人版和企业版共享同一套语义协议**，底层存储可以替换；不是个人版一套模型、企业版另一套模型。

因此，真正的「窄腰」不是数据库协议，而是「记忆/查询/作用域/权限/沉淀」的领域契约。谁实现存储都可以换，但上层的记忆语义和权限语义不能换。

### 目标架构：协议族怎么切

```mermaid
flowchart TD
    A["外部协议<br/>MCP / REST / 版本化 JSON 契约"] --> B["窄腰契约<br/>MemoryRecord / Query / ScopeRef / ACL / WikiPage / Job"]
    B --> C["记忆层<br/>hot / cold / archive / wiki / rules / profile / network"]
    C --> D["检索编配<br/>profile / arm / fusion / gate / expand / rerank"]
    D --> E["端口<br/>MemoryStore / VectorIndex / GraphStore / DocumentStore / BlobStore / Outbox / Scheduler / Embedder / Reranker / Policy"]
    E --> F["本地适配器<br/>SQLite / Qdrant / FastEmbed / 文件"]
    E --> G["企业适配器<br/>Postgres+pgvector / 对象存储 / OpenSearch"]
```

关键设计原则：

1. **窄腰是领域契约**：`MemoryRecord`、`RetrievalRequest`、`ScopeRef`、`Principal`、`WikiPage`、`ConsolidationJob` 必须版本化，并成为 MCP/REST 和内部服务共同依赖的稳定层。
2. **端口按能力定义，不按数据库定义**：`MemoryStore`、`VectorIndex`、`GraphStore`、`DocumentStore`、`BlobStore`、`Outbox/UnitOfWork`、`SchedulerLease`、`Embedder`、`Reranker`、`Policy`，每个端口声明自己的事务、快照、过滤、全文、图遍历、CAS 能力。
3. **scope 是横切维度，不是分库维度**：`tenant_id / scope_id / owner / visibility / ACL` 在领域契约里显式存在；存储可以用共享表 + 行级安全，也可以按租户独立库，但对上层是同一个 `AccessPolicy`。
4. **检索管线保留现有资产**：`Pipeline`、arms、fusion、gate、stages 已经是正确的骨架，不需要推倒重写；需要的是把「具体臂和具体存储」换成端口与 profile 注册表。
5. **「完全可替换」要改成「按能力可替换」**：不存在所有后端都支持同样语义的存储。事务、强一致快照、向量过滤、全文打分、图遍历、图数据库约束，这些能力必须显式协商；不支持时明确降级或拒绝，不能假装模拟。

### 逐项判断

#### 分层可替换：方向正确，但不能做成大而全的抽象层

好的部分：

- 记忆层、检索层、存储层、模型层分开，是正确方向。
- 现有 `Pipeline` 已经有组合式设计，继续演进成本最低。
- 分层之后，个人版的 SQLite/Qdrant 和企业版的 Postgres/pgvector 可以是两个适配器，而不是两套业务代码。

不合适的地方：

- 不能把所有东西都抽象成「可替换组件」，最后变成每个 backend 50 个方法的假通用接口。
- 不能只靠配置文件拼接；需要能力矩阵、明确的失败语义、契约测试。
- 不要把检索分支继续写在 `MemoryService` 里；`_build_recall_pipeline` 这种手写装配应该变成 `RetrievalProfile` 注册表。

**判断：值得做，但第一步是「窄腰 + 2 个适配器」，不是先设计一套宏大框架。**

#### 统一数据库存储协议 / 适配层：一半对，一半错

对的部分：

- 抽离存储接口、封装适配层、外部使用统一协议，这个方向正确。
- 企业版确实需要关系库、向量库、对象存储、全文索引、审计、备份、配额、租户隔离。
- 宿主不应该再知道 `memory_graph.sqlite` 这种文件名。

错的部分：

- **不要发明「通用 SQL 存储协议」。** 把 SQLite、Postgres、Qdrant、S3 强行包成同一个 SQL 风格接口，会制造最低公分母：事务语义被吞、向量过滤被模拟、图遍历变慢、对象存储被迫伪装成表。
- 统一应该发生在两层：
  1. **内部领域端口**：`MemoryStore`、`VectorIndex` 等；
  2. **外部服务协议**：MCP/REST/JSON Schema，以及 `StorageAdmin` 的 export/import/validate/backup/migrate。
- 真正该去掉的是 **mem0 和固定 provider 的耦合**。mem0 的 payload 扁平化、provider 配置、运行时补丁已经多次成为问题来源；目标架构里它最多是一个遗留适配器，不应再是核心数据模型。
- 企业隔离不要默认「每个租户一个 collection / 一个数据库」。更现实的起点是共享 schema + `tenant_id` + RLS，或按租户选择独立库；向量侧按 tenant payload 分区并建索引，collection 数量爆炸是运维灾难。
- **utility 必须同步改**：企业快照不能再靠复制 Qdrant 目录和 SQLite 文件，应该调用 gateway 的存储管理协议。

推荐的企业第一适配器：

- Postgres + pgvector 承载关系数据、记忆图、outbox、调度、质量、项目图；
- S3 兼容对象存储承载 wiki 页面、附件、快照和导出包；
- 全文检索先用 Postgres FTS 或 OpenSearch，按规模再拆；
- 先做一个企业适配器和一个本地参考适配器，不要一开始写五种后端。

**判断：存储层改造必须做，而且应该尽早做；但「通用数据库协议」是不合适的提法，应该是「领域端口 + 适配器 + 能力协商 + 统一服务协议」。**

#### Wiki 文件记忆：适合做知识/文档层，不适合做唯一记忆

好的部分：

- 人类可读、可编辑、可 diff、可 Git 版本化、可离线带走，适合企业流程、规范、SOP、项目文档、规则沉淀。
- 已有雏形：`notes/`、`Extracts/`、`MCP/Rules/norms_*.md`，以及 `summarize` 写 Markdown、git commit 的流程。
- 作为「知识源」比纯向量库更可控：可审阅、可回滚、可追溯。

不合适的地方：

- 不能把 wiki 文件当成热层记忆或唯一事实源。高频写入、并发编辑、去重、状态机、向量检索、租户 ACL，都不是 Markdown 文件擅长的。
- 现有笔记层问题已经暴露过：
  - `NotesArm` 每次 `os.walk` 扫目录，没有索引；
  - `Extracts` 曾因摘要管线读取字段错误产生编造内容，审计发现 26 份编造/部分编造；
  - `MCP/Rules` 只是平铺的 `norms_*.md`，没有规则优先级、生效时间、作用域继承。
- 不要让 LLM 直接覆盖用户原始笔记。写操作要有 staging、diff、审阅、版本和 provenance。

正确形态：

- `WikiPage`：ID、路径、标题、frontmatter、scope、owner、ACL、版本、内容哈希、链接、来源、状态。
- Markdown 是 **source of truth**；全文索引、向量索引、链接图、规则索引都是 **derived index**，可重建。
- 写入用乐观锁和版本校验；LLM 生成的内容先进入待审区，不直接覆盖。
- 统一现有 `notes`、`Extracts`、`MCP/Rules` 到一个 wiki/document 层，不要再新增第四套目录。
- wiki 负责「知识文档和规则沉淀」，hot/cold 负责「事实记忆和检索」，两者通过蒸馏/提炼任务双向流转。

**判断：wiki 是好的，但它是「知识层」而不是「记忆层」的全部；优先级应排在存储端口之后。**

#### 睡眠启发：适合做离线巩固管线，不适合照搬 NREM/REM

知乎原回答页面被 403 拦住，没有读到答主的具体论证；下面只按题目和睡眠研究共识分析，不冒充原文。

睡眠在动物中广泛存在，但**没有一个被普遍接受的单一进化功能**。常见解释包括：能量/生态位适应、记忆巩固与离线重放、突触稳态与整体下调、代谢废物清除、免疫和修复、预测处理与模型更新等。它们并不互斥。

对系统架构真正有用的不是「模拟睡眠阶段」，而是这些机制：

- **在线/离线分离**：写入走轻量路径；高成本整理放到后台窗口。
- **重放与强化**：抽样近期经验，强化反复出现的关联。
- **压缩与抽象**：episodic 事实 → semantic 摘要/规则。
- **去重与矛盾处理**：合并重复、标记争议、退役旧版本。
- **遗忘与归档**：按价值、访问、稳定性衰减，避免无界增长和噪声。
- **重建与校准**：换嵌入模型后重建索引、重新标定阈值。
- **预算与可观测性**：每次巩固有令牌/时间预算、租约、幂等、失败可续跑。

现有代码已经有这些零件：`consolidate.run_daily`、`run_weekly`、`replay.run_replay`、`forgetting`、`archive`、`scheduler`。所以睡眠方向不是「从零造新系统」，而是：

- 把这些任务从存储实现里解耦，变成可替换的 `ConsolidationPipeline`；
- 明确在线写入和离线巩固的边界；
- 用指标证明巩固提升了召回、降低了噪声、控制了延迟。

**判断：睡眠类比是好的设计语言，但不要照搬 NREM/REM，也不要用「睡眠阶段」替代工程上的任务、预算和验收。**

#### Memorilla：适合做研究型潜空间召回臂，不适合做基础层或第一步

Memorilla 的核心做法是：文档先用冻结的 Qwen3-Embedding-4B 编码一次并持久化；每个查询由一个可训练的 memory module 读取整个文档集合的 embedding，输出固定 `K=16` 个 query-conditioned 软 token，投影到冻结 Qwen3-8B 的输入 embedding 空间。

关键事实：

- 可训练的是 memory module，论文中约 194M 参数；解码器冻结。
- 训练分三阶段，数据规模大；官方说明训练需 4×H100 约 19 小时、下载约 310 GiB 数据；推理示例需要 80GB GPU。
- 在 8 个 benchmark 中 5 个最优；FactKG 84.33% vs 全上下文 80.43%，token 少 108×；512 文档延迟 0.74s vs 19.9s。
- 但它会丢细粒度事实和精确名称，NarrativeQA 的 ROUGE、PubMedQA 等并非最优；论文自己提出需要和文本检索混合。
- 它要求能访问冻结 LLM 的输入 embedding 空间，不是通用 OpenAI API 就能直接接的「记忆库」；也没有租户 ACL、来源追踪、事务、审计。

**判断：**

- 作为研究方向是有价值的：它证明了「对全集合做 query-conditioned 读出」能补足普通 top-k RAG 在跨文档、个性化、隐式关联上的短板。
- 作为当前架构的基础层不合适：它不解决存储、权限、版本、精确事实和可解释来源，反而增加 GPU 和模型绑定成本。
- 正确位置是未来一个可选的 `LatentMemoryArm` / `ContextCompressor` 端口，和文本 RAG 混合，只在个人化、长文档、跨记忆关联等评测集上证明收益后启用。

### 推荐推进顺序

| 阶段 | 做什么 | 关键产出 | 为什么此时做 |
| --- | --- | --- | --- |
| P0 | 定领域契约、scope/ACL、端口、能力矩阵 | 版本化契约、端口定义、契约测试、ADR | 后面所有层都依赖同一语义；不先定就会各自造模型 |
| P1 | 把现有 SQLite/Qdrant/mem0/fastembed/notes 收进本地参考适配器 | 领域服务不再直连 SQL/Qdrant；检索 profile 化；行为回归通过 | 这是「分层可替换」真正落地的一步，也是企业适配器的对照实现 |
| P2 | 做企业存储适配器与统一管理协议 | Postgres+pgvector+对象存储；租户隔离、备份恢复、迁移；utility 改用 gateway API | 企业能力必须建立在端口上，否则又把 SQL 写死进业务 |
| P3 | 把 wiki/notes/Extracts/Rules 收成文档知识层 | `WikiPage`、链接、版本、ACL、派生索引；分层规则沉淀 | wiki 需要文档存储、权限和索引；太早做会变成新的孤立目录 |
| P4 | 睡眠式离线巩固管线 | `ConsolidationPipeline`：重放、压缩、去重、矛盾、遗忘、归档、重建索引 | 巩固会同时改写多个记忆层，必须有稳定端口和可观测指标 |
| P5 | Memorilla 独立实验 | `LatentMemoryArm` 原型、评测集、与文本 RAG 混合对比 | 研究型组件，不能挡在存储/权限/产品化之前 |

#### 先做 P0 + P1

1. **定义窄腰契约**
   - `MemoryRecord`（内容、层、状态、版本、作用域、来源、证据、重要度、维度）
   - `RetrievalRequest` / `RetrievalResult`
   - `ScopeRef` / `Principal` / `AccessPolicy`
   - `WikiPage` / `ConsolidationJob`
   - 每个契约有 JSON Schema 和契约测试。

2. **定义端口**
   - `MemoryStore`、`VectorIndex`、`GraphStore`、`DocumentStore`、`BlobStore`、`Outbox`、`SchedulerLease`、`UsageStore`、`QualityStore`、`ProjectGraphStore`、`Embedder`、`Reranker`、`Policy`。
   - 每个端口写清事务、快照、过滤、批量、分页、能力限制。

3. **把 scope/ACL 从存储细节提升为领域概念**
   - 不再靠每个 SQL 末尾补 `scope_id=?`、每个 Qdrant 查询补 payload filter。
   - 个人/授权/全局三种检索模式由 `AccessPolicy` 明确裁决。

4. **收拢现有实现**
   - 先让本地参考适配器跑通现有行为；保留 `Pipeline` 组合骨架。
   - 检索臂只依赖 `Retriever` 端口，不再直接 `sqlite3.connect` 或 `QdrantClient`。
   - 评估是否彻底移除 mem0；目标架构里不应该再暴露 mem0 的 payload 形状。

5. **把 utility 从文件契约上移开**
   - utility 不再直接备份 `memory_graph.sqlite`、`memory_sync.sqlite` 或复制 Qdrant 目录。
   - 改为调用 gateway 的 `storage export/import/validate/migrate` 协议；宿主只认外部协议。

#### 明确不要先做

- 不要先写「通用 SQL 存储协议」。
- 不要先上 Memorilla；不要先让 wiki 取代 hot/cold。
- 不要把部门/个人层级做成独立数据库；scope 是逻辑视图和 ACL。
- 不要为了兼容保留旧 schema、mem0 payload 和文件名；可以不做兼容，但仍要保留行为契约、迁移校验和回归评测，否则无法判断新后端是否正确。

### 最关键的取舍

1. **窄腰要窄。** 先定义少量稳定领域契约和 8 个左右端口，不要设计一个覆盖所有数据库特性的超级接口。
2. **权限必须在领域层。** 如果 scope/ACL 仍散落在 SQL、Qdrant payload、笔记路径三处，企业版一定会在某个新臂或新适配器漏掉。
3. **不要用「可替换」掩盖能力差异。** 某些后端没有强事务、图遍历或向量过滤；协议要显式声明能力，不能静默降级。
4. **不要用「不考虑兼容性」跳过验证。** 可以放弃旧表和旧接口，但不能放弃行为回归和迁移验收；否则只是换了一套更难排查的存储。
5. **先存储协议，后记忆玩法。** wiki、睡眠、Memorilla 都会增加新的数据形态和查询模式；如果先做它们，就会把当前的 SQLite/Qdrant 目录耦合复制三份。

### 依据

- 存储文件清单与 SQLite 现状：`agent-gateway/src/agent_gateway/core/storage.py:174`、`services/memory/store.py:47`、`services/memory/sync_store.py:29`、`services/scheduler/leases.py:20`、`services/graph/store.py:14`、`services/proxy/usage_db.py:52`。
- 热层/冷层固定实现：`services/memory/hot.py:274-320`、`services/memory/runtime.py:200-225`、`core/embedder.py`。
- 检索装配与管线：`services/memory/service.py:1173-1260`、`services/retrieval/pipeline.py`、`services/retrieval/types.py`、`services/retrieval/arms/recall.py:577-677`。
- 巩固、重放、遗忘与归档：`services/memory/consolidate.py:766`、`:1252`、`:1374`、`services/memory/replay.py`、`services/memory/forgetting.py`、`services/memory/archive.py`。
- 笔记与规则：`services/summarize/constants.py:18-22`、`services/summarize/writer.py:114`、`services/summarize/summary_rules.py:367`、`core/config.py:385`。
- 宿主耦合：`utility/Sources/Core/GatewayDomainContracts.swift:54-65`、`utility/Sources/Core/Archive/ArchiveScope.swift:64-95`、`utility/Sources/Core/Archive/MemorySnapshot.swift`、`utility/.claude/docs/architecture/portability.md:35-38`。
- [Memorilla 论文摘要](https://arxiv.org/abs/2610.21375)、[Memorilla 方法正文](https://arxiv.org/html/2610.21375v3)、[Memorilla 官方代码与训练/推理说明](https://github.com/snap-stanford/memorilla)、[Memorilla 项目页](https://memory.stanford.edu/)。
- [Sleep function: an evolutionary perspective](https://www.x-mol.com/paper/1570560839688359936)（The Lancet Neurology）；睡眠巩固/突触稳态相关综述。
- 知乎原回答：`https://www.zhihu.com/question/2069724416724952593/answer/2100366994562348490`，抓取时返回 403，未能读取原文。用户随后提供了原文，以下补充按原文修正。

### 补充与修正（2026-12-30）

#### Wiki 不是普通笔记层，而是 Agent 知识/信念层

用户明确：现有笔记层虽然人类可读，但与 Agent 检索层配合较差，目标是 [OpenClaw Memory Wiki 技术文档](https://blog.devtang.com/2026/04/08/openclaw-memory-wiki-technical-guide/) 这一方向的 wiki 记忆。

该方案的关键机制：

- 文件式记忆底座：`MEMORY.md`（长期事实/偏好/决策）、`memory/YYYY-MM-DD.md`（每日笔记）、`DREAMS.md`（梦境/巩固摘要）。
- Memory Wiki 是叠加在核心记忆之上的**伴生层**，不替换核心记忆；支持 `isolated`（独立策展知识库）与 `bridge`（读取活跃记忆插件的公开 artifacts）两种模式，默认建议 isolated。
- 确定性页面布局：`sources/`、`entities/`、`concepts/`、`syntheses/`、`reports/`、`_attachments/`、`_views/`；编译缓存 `{notes}/.wiki-cache/claims.jsonl`。
- 结构化 Claim/Evidence：frontmatter 中每个 claim 带 `claim`、`confidence`、`source`、`updated`、`status`（`active` / `contested` / `resolved` / `stale`），使 wiki 成为可追踪、可质疑、可溯源的信念层，而非笔记堆。
- Agent 检索配套：`wiki_search` 混合向量、BM25、新鲜度、置信度；`wiki_get` 按 id/path 读取；`wiki_apply` 做窄范围元数据/综合变更；`wiki_lint` 检查溯源缺口、矛盾、开放问题；编译后的 `claims.jsonl` 供运行时直接查询，避免每次解析 Markdown。
- 矛盾聚类、过时性仪表盘、新鲜度加权；Dreaming 流程为 collect → score（得分/召回频率/查询多样性）→ promote 到 `MEMORY.md` → document 到 `DREAMS.md`，带游标检查点。

因此修正前一节的判断：

- wiki 不是「排在存储之后的文档层」，而是**记忆体系的核心 Agent 界面之一**；其 Claim/Evidence 模型应进入 P0 契约，本地 wiki 垂直切片应提前到 P1 与本地适配器一起验证。
- 现有 `notes` / `Extracts` / `MCP/Rules` 的不足不只是「没有索引」，而是缺少结构化 claim、证据链、状态、矛盾/过时治理、编译缓存和面向 Agent 的工具协议。
- 仍需保留「不替换 hot/cold」的边界：wiki 是经过策展的知识/信念层，原始事实记忆与高频写入仍由 hot/cold 承载；但 wiki 必须是一等检索对象，不是旁路文件。

#### 三层定义与 P1 范围对齐（2026-12-31）

- 现有记忆三层是热层（mem0 + Qdrant）、冷层（Qdrant 独立集合）、笔记层（`{notes}/`）；`{notes}/Extracts` 是记忆从热/冷层沉淀到笔记层的产物，不是与 `{notes}/` 并列的一套独立目录。
- P1 在「本地参考适配器 + wiki/claims 垂直切片」基础上明确：wiki 存放在 `{notes}/wiki/{确定性布局组织}`（sources/、entities/、concepts/、syntheses/、reports/、_attachments/、_views/、MEMORY.md、memory/YYYY-MM-DD.md、DREAMS.md，编译缓存 `{notes}/.wiki-cache/claims.jsonl`）；`{notes}/Extracts` 不再使用、存量迁移到 wiki，记忆 → 笔记层的沉淀链路改接到 wiki 并同步改 `services/summarize/` 与相关契约/提示词；热/冷层不动、不加运行时开关、不做企业适配器。
- 企业承载边界：向量侧已有共享 Qdrant（`memory.qdrantUrl`）与租户命名空间隔离能力，可支撑少量租户隔离起步；本地单进程锁、mem0 耦合、单机 SQLite 与缺少对象存储决定规模化高可用须留到 P2。

#### 睡眠原文的核心不是「记忆巩固」

用户提供的原文（作者：浪漫的夏天）主旨：

- 睡眠不是少数动物的习惯；在所有被严格测试过的有神经系统动物中普遍存在，包括水母、水螅等原始神经网生物。
- 睡眠功能被解释为**修复与稳态维护**，而不是简单的「给大脑加固记忆」：
  - 神经元 DNA 双链断裂修复：斑马鱼睡眠时染色体运动增强、PARP1 修复酶获得窗口；
  - 突触内稳态假说：清醒使突触广泛增强，睡眠进行全脑整体下调/修剪，保留相对重要连接，避免信噪比崩塌；
  - 类淋巴系统清除：慢波睡眠时间质间隙扩大，脑脊液冲刷代谢废物；
  - 全身氧化还原：睡眠剥夺导致肠道 ROS 累积、屏障破坏，抗氧化可挽救；
  - 海豚/海狮单半球睡眠、雨燕飞行中微睡眠，说明睡眠不可删除，只能被妥协。
- 原文的哲学结论：睡眠可能是生命的初始稳态，清醒才是高成本、危险、临时性的「外出」；睡眠不是清醒的退让，而是回到修复态。

对架构的修正：

- 不应把「睡眠」等同于记忆巩固或 replay 强化；**睡眠维护**（修复、整体下调/归一化、修剪、清除、索引重建、快照）与**梦境/巩固**（collect → score → promote → document）应拆成两条管线。
- 现有 gateway 的 `consolidate`、`replay`、`forgetting`、`archive` 只覆盖了部分「梦境/巩固」与「归档」，缺少独立、可观测、幂等的**睡眠维护**：证据/溯源修复、悬空引用修复、弱连接裁剪、全局分数归一化、过期缓存清理、索引一致性重建、孤儿数据清理。
- 在线/离线分离更有依据：清醒路径应尽量轻，高成本维护放到离线窗口；不能因为在线请求忙就取消维护（睡眠是必需功能，不是可选优化）。
- 不要照搬 NREM/REM 标签；OpenClaw 的 Dreaming 可借鉴其 collect/score/promote/document 流程与游标，但必须和「睡眠维护」分开建模、分别验收。

#### 修正后的推进顺序

| 阶段 | 内容 | 变化 |
| --- | --- | --- |
| P0 | 领域契约 + Claim/Evidence/Status + scope/ACL + 端口/能力矩阵 | wiki 的 claim 模型前置到契约 |
| P1 | 本地参考适配器 + wiki/claims 垂直切片 | wiki 不是 P3，而是与本地端口一起验证 |
| P2 | 企业存储适配器 + 统一管理协议（Postgres+pgvector+对象存储） | 不变 |
| P3 | 分层规则沉淀与三种检索模式（personal/authorized/global） | 规则作为带 scope/authority/有效期的 claim |
| P4 | 睡眠维护管线 + 梦境/巩固管线 | 拆成两条独立管线，不混为「记忆巩固」 |
| P5 | Memorilla 独立实验 | 不变，最后做 |

#### 补充依据

- [OpenClaw Memory Wiki 技术文档](https://blog.devtang.com/2026/04/08/openclaw-memory-wiki-technical-guide/)。
- 知乎原文（浪漫的夏天）及其参考文献：Nath et al. 2017（Cassiopea 睡眠样状态）、Kanaya et al. 2020（Hydra 睡眠样状态）、Zada et al. 2019（睡眠与神经元 DNA 修复）、Tononi & Cirelli 2014（睡眠与突触内稳态）、Xie et al. 2013（睡眠代谢物清除）、Vaccaro et al. 2020（睡眠剥夺与肠道 ROS）、Rattenborg et al. 2016（飞行中睡眠）。

#### 日/周任务与睡眠协议

日任务、周任务可以抽象成睡眠协议，但准确说：日/周是触发频率，不是协议本身；协议定义周期、阶段、预算和可恢复性，daily/weekly 只是两个 profile。

`SleepProtocol` / `SleepCycle` 应包含：

- 输入：scope、触发方式（nightly / deep / idle / manual）、时间与 token 预算、lease。
- 阶段：`repair`（证据/溯源、悬空引用、索引一致性、孤儿节点）、`downscale`（热度衰减、弱边裁剪、归一化、度上限）、`clear`（归档、过期清理、缓存/垃圾、vacuum）、`dream`（压缩、合并、重放、wiki claim 晋升）、`verify`（检索质量抽检、索引重建、快照、指标）。
- 约束：阶段独立、幂等、可跳过、可续跑、dry-run、trace；单阶段失败不拖垮整个周期。

现有任务映射：

| 现有任务 | 实际职责 | 归属 |
| --- | --- | --- |
| `run_daily` | score、reconcile、decay、建突触、压缩、合并、replay | `downscale + dream`，当前混在一起 |
| `run_weekly` | 矛盾检测、归档、分层、弱边解绑、过期清理、度上限、vacuum | `repair + clear + verify` |
| `archive`、`projection_drain`、`auto_calibrate` | 一致性/运维 | 放 `HousekeepingProtocol`，不硬塞进 sleep |

推荐 profile：

- `nightly`（日）：短、轻，主要 `downscale + dream`，只做低成本 repair。
- `deep`（周）：完整 `repair + clear + verify`，包括矛盾复核、归档、重建索引、快照、vacuum。
- `manual` / `idle`：手动和空闲触发。

边界：睡眠维护与梦境/巩固仍是两条子管线，协议只负责编排；不要把所有日任务都叫「睡眠」。调度统一到 `SleepProtocol` 的 trigger/profile，预算与租约进入协议。`SleepCycle` 契约可在 P0 先定，P4 再把现有 daily/weekly 作为 legacy profile 迁移。

#### 需求终态契约（最终需求理解一致）

执行会持续改变代码、接口和计划，详细计划必然过期，不能承载一致性。需要固定的是**需求终态契约**：

- 为什么做：问题与用户意图；
- 做成什么样算完成：最终可观察状态、必须成立的不变量；
- 验收场景：给定什么条件，结果必须是什么；
- 边界：scope、非目标、约束、权限/作用域、术语定义；
- 需求级决策：只记录「用户改变了什么要求」，不记录「代码怎么改」。

执行计划、文件任务、接口、迁移和测试步骤都是可丢弃的派生品，每次执行重新生成，不能反向修改需求终态。实现变化不更新需求；只有用户改变意图时才更新契约，并做版本变更、标明旧结论被谁替代。

一致性保证：

1. 新会话只读需求终态契约，先复述「做什么、什么算完成、什么不做」；
2. 用验收场景/测试验证，而不是对照某次实现计划；
3. 每次执行产出证据，证明终态仍成立；
4. 需求变化显式版本化，保留 `supersedes` 关系。

研究记录只做背景资料，不承担需求终态契约的职责。

## 无企业级适配的 SQLite 容量边界（2027-01-02）

八个仍直连本地 SQLite、业务侧未接入企业后端端口的库都不能支撑多节点、高并发的企业量级调用；其定位是单机单写、中小规模场景。

| 库 | 用途与连接 | 企业化瓶颈 |
| --- | --- | --- |
| `memory_graph.sqlite` | 记忆图节点、边、突触、锚点与实体；按租户根目录一库，租户内多 `scope_id` 共库；WAL + `busy_timeout=10000`，短连接现连现关 | 单写锁；全表维护随数据量退化；无读副本，只读连接遇 pending WAL 需整库复制到临时目录 |
| `cold_sync.sqlite` | `synced(hash, at)` 去重表；直接 `sqlite3.connect`，未设 WAL 与 `busy_timeout`，异常被吞 | 并发写直接 `database is locked`，失败被静默当作未同步 |
| `tool_output.sqlite` | `tool_output_log` 追加表，保留 5 天、仅在初始化时删除过期行；直接 `sqlite3.connect` | 高频写入单写锁；删除后不主动回收空间，文件持续增长 |
| `data/memory_sync.sqlite` | 记忆投影队列、扫描游标与已见记录；主路径走 `durable_connection`，局部直连 `sqlite3.connect(timeout=1.0)` | 单写队列吞吐受限；局部短忙等待在并发投影下易失败 |
| `data/scheduler_state.sqlite` | 调度租约与任务状态；走 `durable_connection` | 多节点争抢同一租约文件，无共享租约后端 |
| `token_usage.sqlite` | `api_usage`、`gateway_log` 与用量缓存；直接 `sqlite3.connect`，清理时短忙等待 | 高频请求写入单写锁；追加写与清理竞争 |
| `quality.sqlite` | 质量评分结果与缓存；直接 `sqlite3.connect`，WAL + `busy_timeout=1000` | 单写锁与 1 s 忙等待；多节点无法共享评分缓存 |
| 项目 `graph.sqlite` | 单项目代码图与符号索引；按项目目录一库，直接 `sqlite3.connect`，WAL + `busy_timeout=5000` | 每项目单写文件，无法多节点共享索引与并发重建 |

后续企业级适配必须补上以下四项，本轮只记录研究结论，不改代码：

- 统一接入 `core/db.py:durable_connection`，补齐 WAL、忙等待、重试与损坏归档，消除散落的裸 `sqlite3.connect`。
- `memory_graph.sqlite` 与项目 `graph.sqlite` 的多节点读写是图层的企业化卡点：需迁至共享关系库，或按租户 / `scope_id` / 项目拆库打散单写者。
- `cold_sync` 去重、投影队列、调度租约、工具输出、用量与质量记录迁至已有 Outbox / SchedulerLease / UsageStore / QualityStore / 企业后端端口，并配套明确的过期清理、空间回收与共享租约。
- 验收以并发写压测、忙等待行为与游标续跑为准；单次实测数字留在证据记录，不作为通用阈值。

> 依据：`agent-gateway/src/agent_gateway/core/db.py`、`services/memory/store.py`、`services/summarize/storage.py`、`services/proxy/usage_db.py` 与 P4 隔离 VM 证据记录。
