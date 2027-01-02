# 记忆神经网（memory brain v3）

本文说明记忆神经网的存储、建边、检索与运维不变量，回答「哪些改动会破坏图、换模型后要重算什么」。
源码在 `agent-gateway` 仓（`services/memory/`），本仓只做宿主接入与打包。修改前读本文件与
`agent-gateway/.agent/plans/archive/2026-11-11-memory-brain/plan.md`。

## 数据流

原始记忆（`memory_nodes`，hot/cold 两层）→ episode 分组为神经元（`neurons`）→ 每日建边
（`synapses`）→ 检索时按 CSR 图扩散/吸引子 → 召回强化与夜间重放调整权重。

- 图存储：`memory_graph.sqlite`（v14 schema，`PRAGMA user_version=14`，含 `idx_nodes_episode` 表达式索引、`scopes`/`networks` 表与 scope 列、`entities`/`anchors`/`entity_aliases` 的 `owner_user_id`；`anchors`/`entity_aliases` 的遗留 `scope` 列已在 v14 删除，升级旧库时先把非空 `scope` 迁入 `scope_id`/`owner_user_id` 再重建表并去重别名；个人旧 self 实体/锚点/别名归并到 scope canonical self（v13 及更早库连接时幂等修复，写入不静默吞唯一冲突），共享 scope self 按用户隔离，共享旧 self 按 evidence 重建或降级 `legacy_self`；升级前按版本生成 `pre-v14` 备份，迁移幂等可续跑）。
- 关键表：`neurons`（质心、稀疏码、层级）、`synapses`（权重、kind、inferred）、
  `neuron_members`、`memory_nodes`、`entities`/`entity_mentions`、`memory_edges`（事实边）、
  `anchors`/`entity_aliases`（记忆锚点与别名）、`entity_merges`（实体归并审计）、`fact_embeddings`（强锚点事实嵌入）、`anchor_summaries`（锚点画像摘要缓存）、`replay_runs`（重放审计）、`activation_buffer`、`scopes`/`networks`（作用域与分层神经网容器）。
- 图索引：`GraphIndex` 是内存 CSR，30 秒 TTL 重建；扩展开销亚毫秒级，禁止在检索路径回到 SQL。

## 分组

- 写入继承：与近邻相似记忆（至多 3 条）比较，`semantic_score ≥ 0.65` 的组按多数投票继承，满 8 条跳过。
- 分组只由写入侧 `episode_id` 决定；日任务与周任务不再改写已有分组（原先的 LLM split/merge 治理已于 2026-11-28 移除）。
- `neurons.importance` 由成员节点 importance 均值/10 聚合；重放种子只取有活跃突触的神经元。

## v4 边表

- `memory_edges.type` 只放受控枚举（`supersedes`、`episode`、`derived_from`、`disputes`、`relates`、`mentions`、`fact`），
  自由谓词写入 `predicate` 列，唯一键为 `(from_id, to_id, type, predicate)`。
- 事实边只由 `entities.merge_fact` 写入；`graph.add_edge` 拒绝 `fact`，避免空谓词边。
- v3→v4 在 `store.connect` 内自动迁移：先 `VACUUM INTO` 备份为 `<db>.pre-v4-<时间戳>.sqlite`，
  再在单事务内把旧表改名为 `memory_edges_v3`、建新表、复制、删除旧表。失败回滚，进程被杀由 WAL 恢复。
- 旧代码读到 v4 库不会重建表，但事实边查询为空；回滚用备份覆盖原库后重启 MCP。
- `graph.store.stats()` 的 `unresolved` 已排除 `external`，新增 `unresolved_external`；
  审查脚本换口径时以本版本为分界，前后期数据不可直接比较。

## v5/v6/v7/v8/v9 记忆锚点与事实

- v4→v5 在 `store.connect` 内自动迁移：先按日 `VACUUM INTO` 备份为 `<db>.pre-v5-<时间戳>.sqlite`，
  建 `anchors`/`entity_aliases` 表并从 `entities.name`/`entities.aliases` 回填别名（`scope=''`）。
- 单一隐式自我锚点对任意语种、任意国家用户成立：规范名 `self`、`role='self'`，实体 ID 沿用旧规范名「用户」
  的确定性 uuid5 以兼容历史事实/提及；任意语言第一人称由 `entity_extract` 显式契约输出 `role="self"`/
  `name="self"` 并把原文表面形式原样写入 aliases（`role='self_ref'`），代码不维护语种代词词表；
  `protected=1`、`implicit=1`、`priority=10`、`status='active'`，永不降级；历史分裂锚点与身份别名由
  `scripts/migrate_memory_self.py` 幂等合并（`--dry-run`、`VACUUM INTO` 备份、`--limit/--cursor` 分页）。
- 锚点事实复用 `memory_edges(type='fact')`，证据记忆经 `metadata.evidence` 关联 `memory_nodes`；
  画像 facts/memories 不设数量上限，只在 recall 注入时按字符预算裁剪，`anchor_get` 返回全量。
- 自动晋升：活跃记忆 mention ≥ `minMentions`（3）且（活跃事实 degree ≥ `minFactDegree`（2）或
  最高 importance ≥ `minImportance`（7））；活跃非隐式锚点上限 `autoMax`（200），超出按评分降级。
- 解析顺序：别名精确优先（ASCII 词边界、Hangul 前边界、CJK 单字 Han 分词/脚本边界、其余 Unicode 词边界），不足名额时向量模糊补足；
  模糊向量必须 `embedding_model == EMBEDDER_MODEL`、维度一致且余弦 ≥ `fuzzyFloor`（按模型标定/配置），
  模型不匹配不自动重算，交回填脚本处理。
- recall 注入预算：`min(recall.maxChars, max_chars/4)`（默认上限 2000，`<64` 跳过），先占锚点预算
  再裁剪普通结果；锚点异常只 warning 降级，不打断 recall。
- 回填脚本：`scripts/backfill_memory_anchors.py --db <path> [--dry-run] [--limit N] [--user-id <id>]
  [--embeddings-only] [--force]`；真实运行先 `VACUUM INTO` 备份为
  `<stem>.pre-anchor-backfill-<stamp>.sqlite`，`--dry-run` 只读且不写库。
- `memory.anchors.*` 12 个键（`enabled`/`autoPromote`/`minMentions`/`minFactDegree`/`minImportance`/
  `autoMax`/`fuzzyMatch`/`fuzzyFloor`/`recall.maxAnchors`/`recall.maxRelated`/`recall.maxChars`/
  `recall.maxFacts`）为 gateway 原生配置，全部经 `MEMORY_ANCHORS_*` 覆盖；**不新增**
  `default-config.yaml` 或 Swift 配置键。`recall.maxFacts` 默认 8（1..20）。
- 锚点事实相关性权重与上限走 gateway YAML 调优键 `memory.anchors.relevance.*`（`lexicalWeight`、
  `vectorWeight`、`profileWeight`、`coreBoost`、`coreSlots`、`coreDirectLimit`、`maxCandidates`、
  `embedBatch`、`sqliteChunk`）与 `retrieval.rerank.minScore`；各权重置 0 关闭对应信号，
  `coreSlots` 默认空（不启用核心加权与直通）。这些键同样不进入 `default-config.yaml` 或设置界面。
- 冷层 Qdrant payload 写入 `scope_id`、`owner_scope_id`、`visibility_scope_id` 与 `protected`；迁移脚本
  `migrate_cold_scope.py` 对已有复合 scope 的点补齐缺失 scope 字段与 `protected` 且保持 point id 不变，
  仅 legacy 无 scope 点重建 id；SQLite 冷层投影 `node_meta` 保留 `protected`。冷层迁移或节点 id 重写时
  把旧 point id / node id 保留在 `metadata.legacy_ids`，冷层召回与 episode 展开把 point id 解析为当前
  节点 id 返回（按 `node_visible` 过滤），`memory_get` 按 `metadata.point_id` / `legacy_id` /
  `legacy_ids` / `node_id` 均可解析；热度更新仍使用原始 point id。
- v8→v9 迁移：`store.connect` 先 `VACUUM INTO` 备份为 `<stem>.pre-v9-<stamp>.sqlite`（同日一次），
  建 `fact_embeddings(edge_id INTEGER PRIMARY KEY, model, dims, text_hash, vector BLOB, updated_at)`；
  向量为 float32 小端字节，`model` 存 `EMBEDDER_SPEC.identity`，`text_hash` 为 `predicate object` 文本哈希，
  任何一项不匹配即视为失效并在召回时重算。
- v5→v6 迁移：`store.connect` 先 `VACUUM INTO` 备份为 `<stem>.pre-v6-<stamp>.sqlite`（同日一次），
  `memory_edges` 增 `category`/`slot`/`polarity`/`confidence` 四列（默认 `other`/`''`/`''`/NULL），
  建部分索引 `idx_edges_fact_profile(from_id, category, slot) WHERE type='fact'` 与
  `entity_merges(merge_id, source_id, target_id, decision, reason, score, merged_at, metadata)`。
- v6→v7 迁移：`store.connect` 启动时先 `VACUUM INTO` 备份为 `<stem>.pre-v7-<stamp>.sqlite`，
  给 `memory_edges(type='fact')` 增 `anchor_worthy`/`anchor_reason`/`functional` 列与部分索引
  `idx_edges_fact_anchor`。
- v7→v8 迁移：`store.connect` 启动时先 `VACUUM INTO` 备份为 `<stem>.pre-v8-<stamp>.sqlite`，
  给 `anchors.role` 与 `entity_aliases.role/source` 加列。
- 受控枚举在 `services/memory/facts.py`：category 为 `profile|relation|preference|device|task_meta|technical|other`
  （前四类为 personal）；slot 为 `residence|spouse|birthday|employer|occupation|preference|''`，
  单值槽位 `residence/spouse/birthday/employer/occupation` 写入时关闭同槽旧边，多值谓词并存；
  polarity 为 `positive|negative|neutral`。禁止按谓词词表做映射，分类由 `fact_classify` 提示词判定。
- 事实写入：`_embed_text`（content + Context）只用于检索与 band 判定；抽取与矛盾判定只传原始 content，
  禁止把 context 送进抽取，避免咨询上下文被抽成个人事实。
- 实体合并：`entity_merge.py` 精确别名命中自动合并；语义候选经 `entity_merge` 提示词判定，置信 ≥0.8
  自动合并、低置信写 `entity_merges(decision='candidate')`，source 实体不物理删除，metadata 记 `merged_into`；
  确定性阻断原因（类型不符、目标为 URL/路径等）与高置信非同一实体写 `decision='rejected'`，已拒绝或已判定的
  配对不再重判，仅 `judge_unavailable` 候选重试。候选审查用 `scripts/review_entity_merges.py`（`summary`/`list`/
  `approve`/`reject`/`reject-blocked`，批量拒绝默认 dry-run，`--apply` 才落库）。
- 锚点画像：`anchor_profile` 每条事实带 `edge_id/category/slot/polarity/personal`，按 `profile_sort_key`
  （personal、有证据、confidence、supports、valid_from、edge_id）排序，不设拟合阈值；recall 注入前只保留
  personal、polarity != negative 且有证据的事实；`anchor_get` 仍返回全量。
- 锚点强相关复核：事实须属于主体自身的稳定个人画像属性并由来源直接以主体为陈述对象；来源体裁不决定
  真假，维度开放无白名单，指令/规则与记忆系统/图谱元数据不是画像。独立 `anchor_validate` 逐项校验
  `subject_bound`/`session_independent`/`source_direct`/`source_about_subject`/`personal_attribute`/
  `stable_general`/`profile_value` 且理由非空；来源缺失、校验不可用/异常/未得出结论保留 `anchor_worthy=NULL`
  （仍 fail-closed，不进画像/recall），只有明确判否才写 0。写入与自动重判、`--rejudge-anchors` 共用同一契约；未回填只计入 `unjudged_count`；
  提示词只写通用原则，行为回归用合成中性数据。单值 slot 按 `functional` 判定关闭同槽旧边、多值并存；实体归并高置信自动、低置信记候选并写审计。
- 自动重判：`memory_edges` 中 active fact 且 `anchor_worthy IS NULL` 的边由 `services/memory/anchor_rejudge.py`
  在 `consolidation_scheduler` 小时 tick 自动处理，每轮最多 80 条、批 ≤40、并发 ≤2、单次调用超时走 `llm.timeout` 且后台重试总尝试 ≤2；无待判或
  LLM 未配置不调用。失败/未知保持 NULL 并将 `anchor_rejudge_attempts`/`anchor_rejudge_next_at` 写入 metadata，
  指数退避 3600s 起、上限 86400s，新边优先；成功写 0/1 并清理重试键，不覆盖其他 metadata。
- recall 命中：隐式自我锚点只匹配 `role='self_ref'` 的自指别名（任意语种）；泛化标签与身份名只精确解析，
  `anchor_get` 不受限。锚点相关性完全本地、不调用 LLM：`fact_relevance.select_relevant` 对活跃强锚点事实
  按 `profile_sort_key` 顺序计算字面重合（`split_terms`）与画像先验分（核心槽位 `residence`/`spouse` 最多 3 条直带），读取 `fact_embeddings` 中持久化
  的 fact 级向量（按 `EMBEDDER_MODEL` 身份/维度与文本哈希校验，缺失或失效时懒回填）计算余弦粗筛，
  取融合分前 20 条送本地 CrossEncoder `bge-reranker-base-int8` 重排，保留正分至多 `recall.maxFacts` 条；
  reranker 不可用或异常时降级为本地字面/画像/向量融合排序（`relevance_degraded=True`），空查询保持画像顺序。
  可观测：`[anchors] relevance` 日志摘要
  （engine、degraded、facts_total、pool_size、kept、filtered、vector_ready/missing/embedded、rerank_scored、latency_ms），
  不包含查询与事实正文。
- v9→v10 迁移：`store.connect` 先 `VACUUM INTO` 备份为 `<stem>.pre-v10-<stamp>.sqlite`（同日一次），
  建 `anchor_summaries(anchor_id, lang, content, facts_snapshot, facts_hash, model, prompt_sha256,
  fact_count, status, last_error, attempts, next_retry_at, updated_at)`，主键 `(anchor_id, lang)`。
- v10→v11 迁移：升级前 `VACUUM INTO` 备份为 `<stem>.pre-v11-<stamp>.sqlite`（同日一次），
  建表达式索引 `idx_nodes_episode ON memory_nodes(json_extract(metadata, '$.episode_id')) WHERE json_valid(metadata)`，
  episode 投影边查询命中索引，避免全表 JSON 扫描。
- 锚点画像摘要：`services/memory/anchor_summary_store.py`（快照/delta/缓存读写/解析/统计）、`anchor_summary_generate.py`（分块与增量生成）、`anchor_summary_refresh.py`（显式 `AnchorSummaryRefreshRuntime`、contextvar 绑定、daemon 队列与状态）读取 `anchor_worthy=1` 且有证据事实，按
  `facts_snapshot` 计算 delta 增量重算（新增/变化事实送双语 `anchor_summary` 提示词，独立分组
  `memory_anchor`；失效要点本地清理，无旧摘要/旧快照/解析失败才全量），要点必须引用输入 `edge_id`，
  增量要点至少引用一个 delta id，解析/校验失败整次不写库并保留旧摘要；`facts_hash`/模型/提示词哈希
  任一不匹配即 stale；刷新为触发式：事实写入/重判/晋升/实体合并钩子经 contextvar 获取当前运行时通知
  （`trigger=write`，无运行时 no-op），`anchor_get`/`anchor_list` 对缺失或 stale 入队兜底（`trigger=access`，
  退避期或 LLM 未配置不入队并计入 `queue.skipped`；定时 `maintenance_anchor_refresh` 仅入队有事实且摘要缺失/过期（含事实清空待清理）的 active 锚点）；`memory-worker` 按租户创建并显式启停运行时，队列 64、并发 2、daemon 线程执行、按 `(db_path, anchor_id, lang)` 去重、队满丢弃计数
  不阻塞、失败写 `attempts`/`next_retry_at` 指数退避 3600→86400s，`stop()` 取消 worker 并忽略迟到结果；
  `anchor_get(refresh=true)` 仅异步入队不等待 LLM。**摘要不注入 recall**。
- 跨锚点只读关联展开：`anchor_get` 附带 `related_profiles`，沿 `memory_edges(type='fact')` 做最多 3 跳
  有界 BFS（仅经 active 锚点，每跳邻居 ≤ `recall.maxRelated`，全局节点 ≤ 30、事实 ≤ 60、单邻居事实
  ≤ 10），排除起点与重复，`via_path` 记录每跳 `edge_id`/方向/谓词/端点，超限返回 `truncated`/
  `remaining`；无 LLM、不写库、不进入 recall 注入（`anchor_profile` 默认不展开）。
- 摘要入口与观测：`anchor_get.anchor.summary`（`sections`、`stale`、`status`、`generating`、`attempts`、
  `last_error_code`、`updated_at`、`fact_count`）、`anchor_get.summary_refresh_requested`、
  `anchor_list` 行 `summary_preview`/`summary_truncated`/`summary_stale`/`summary_generating`/
  `summary_status`/`summary_updated_at`；日志 `[anchor_summary] refresh` 含 trigger/mode/delta 计数/
  chunks/llm_calls/latency_ms 与错误码，不含事实正文与查询；只读状态接口 `GET /api/memory/anchor-summaries`
  返回队列计数（含 `skipped`）、inflight 与 DB 侧 rows/ok/error/stale/missing。
- 批量读取与一致性（阶段 3）：`anchor_list` 经 `anchor_facts.summary_facts_batch` 与
  `anchor_summary_store.summary_views` 单连接批量读取（200 锚点/100 条上限 trace ≤6 次查询，含访问刷新
  active+due 查询；无 stale 不入队时为 4 次），`summary_views` 注入批量事实时仅 1 次摘要行查询；
  `anchor_facts._resolve_active_ids` 用单条 CTE 批量解析 entity_id/name/alias（保留直配优先、大小写不敏感、
  alias scope 与 priority/use_count/entity_id 排序），返回键包含空 token 与单条结果等价；`db_summary_stats`
  单连接批量聚合 active 锚点事实（≤4 次查询）并保持 ok/error/stale/missing/oldest 口径；摘要生成与存储解析
  共用 `_coerce_sections`（bool/非法/越界 `edge_id` 过滤一致）；邻居行查询统一在
  `anchor_relations.iter_neighbor_edges`，`anchor_profile` 与 `anchor_neighbors` 各自投影且行为不变；
  访问触发只对存在主语证据事实且缺失/stale 且非 generating 的锚点入队，仅作 fact object 的锚点不入队；
  `/api/memory/anchor-summaries` 的 DB 统计在 `asyncio.to_thread` 执行不阻塞事件循环。
- 历史回填：`scripts/backfill_anchor_summaries.py --db <path> [--apply] [--force] [--limit N]
  [--cursor ID] [--anchor NAME] [--status]`（默认 dry-run 只读；`--apply` 前 `VACUUM INTO` 备份
  `pre-anchor-summary-*`，按实体 id 游标分页、幂等、增量/全量按差异选择）。
- 历史回填：`scripts/backfill_memory_facts.py --db <path> [--dry-run] [--reclassify] [--extract]
  [--merge-entities] [--rejudge-anchors] [--anchor NAME] [--limit N] [--batch N] [--classify-batch N] [--concurrency 1..4] [--force]`（reclassify 并发上限 2，extract 上限 4）；
  写模式先 `VACUUM INTO` 备份为 `<stem>.pre-fact-backfill-<stamp>.sqlite`，`--dry-run` 只读；
  `--rejudge-anchors` 与自动重判共用 `anchor_rejudge.py` 实现，保留手动游标分页与备份语义。

## v3 建边

- 候选：每个神经元与其它神经元的向量近邻；分数仅用于排序，**写入权重用原始余弦**，
  门槛读取 `retrieval.network.minSynapseWeight`（按模型标定/配置）；同分时用稀疏码 Jaccard 排序（`sparse_floor` 默认 0）。
- LLM 复核：每次构建最多复核 `memory.neuron.llmPairs` 对，**未复核候选不落库**；
  全量回填时曾用「高置信自动接受」临时策略，已按用户要求回滚，不得恢复为默认。
- 桥接：每个非主连通分量补 1 条 `kind='bridge'` 边（权重=最高余弦，绕过写入门槛），
  已归档的桥在下次桥接时恢复为 active。
- 定向补边：`memory_network_backfill.py --only-isolated [--member-max N] [--months 2026-08,...] [--limit N]`
  只处理命中条件的锚点，按最旧优先，`--dry-run` 可预演。`--run-tag` 把标记写入每条边
  `metadata.run`，之后无标签写入经 `json_patch` 合并、不会覆盖。脚本不会自动备份：运行前先做
  `VACUUM INTO` 备份，回滚时停 MCP 后用该备份覆盖原库。
- 稀疏码：2048 维、k=64、带 `context_key`；同一模型空间内可比。

## 嵌入模型不变量（严重，已踩坑）

- `neurons.centroid` 是**派生物**，必须与生成它的 `EMBEDDER_MODEL` 同源同维。
  模型切换后不会自动重算，混维会让图按维度分裂（2026-11-12 生产事故：384/768 混算，
  孤立率 51.6%）。
- 换模型步骤：`scripts/memory_centroids.py`（先 `VACUUM INTO` 备份再写）→
  `memory_brain_backfill.py --sparse --force` → 重建边 → `memory_brain_eval.py` 复核。
- 建边入口发现混维会告警；批量向量查询失败会降级为逐条查询，不再整批丢候选。
- 冷层向量与热层质心只有在同一模型下才可比较；跨模型禁止直接算余弦。
- `core/models.py` 的 `DEFAULT_MODEL_ID`（`sentence-transformers/all-MiniLM-L6-v2`）与
  `LEGACY_TAG`（`minilm384`）保留：生产 Qdrant 集合名（`mem0` / `mem0_archive`）与
  `contracts/memory.json`、`contracts/data.json` 的 `embedder.models` 目录都依赖该 tag；
  改名会让现有集合与契约目录失配。
- `Qdrant/bm25` 稀疏编码器保留：`services/memory/hot.py` 用 mem0 集合的 `bm25` sparse slot
  与企业共享 Qdrant 的混合检索，移除会导致既有集合的稀疏向量无法读写。

## 写入一致性自动取代（2026-12-27）

- 新记忆写入后（热层 `remember` / `remember_batch`、冷层写入）后台执行一致性检查：先由 `entity_extract` 抽取并持久化实体/事实，再汇总同主题 active 旧记忆候选——共享实体（`entity_mentions`）为主，向量近邻（热层检索 + 冷层 Qdrant，分数 ≥ `memory.contradiction.similarityMin`，各 `memory.contradiction.topK`）为辅；候选上限 `memory.consistency.candidateMax`，超限截断并在事件中记录 `remaining`；未送入本轮判定的候选无持久化队列，后续写入或周任务矛盾复核可再次判定。
- 候选按 `memory.consistency.batchSize` 分批送 `contradiction` 提示词，一次返回逐条 `relations`（`supersedes` / `contradiction` / `duplicate` / `supplement` / `unrelated` + `confidence` + `reason`）；仅 `supersedes` / `contradiction` 且 `confidence ≥ memory.consistency.minConfidence` 才自动应用，`protected` 或 `importance ≥ memory.protectImportance` 的旧记忆跳过。
- `supersedes` 退役旧记忆：热层软状态 + 冷层 Qdrant payload `status=superseded` 与 `superseded_by`/`superseded_at` + 图节点状态/投影/事实对账；`contradiction` 标记双方 disputed 并退役较旧侧；显式 `supersedes` 参数同样支持冷层 `point_id` / `node_id`。
- 冷层召回默认过滤 `status=superseded`（`include_superseded` 可回看）；观测事件 `memory_consistency`（server 渠道，marker `[memory] consistency`）记录候选/批次/判定/退役/跳过/截断/剩余/延迟，不含正文与查询。
- 实体抽取与关系判定已分离（抽取由 `entity_extract` 完成）；写入时矛盾检测与日任务矛盾复核共用同一批量判定。

## 检索与维护

- 扩散/吸引子走 `GraphIndex`，SQL 仅作回退；扩展需带预算（`memory_expand` 默认 500 节点）。
- 时间戳：历史 `datetime.now()` 写入的是 naive 本地时间，读取统一经 `forgetting.as_utc` 按本地时区解释后转 UTC；新写入 `last_decay_at` 带 `+00:00`。禁止把 naive 直接当 UTC，否则上海时区会偏移 8 小时。
- 冷层摘要的 `importance` 取全部源记忆的最高值（无源或异常回退 5），避免重要事实被摘要后降级为普通条目。
- 冷层图节点的 `metadata.fact` 取自冷层 Qdrant `payload.content`；2026-11-09（`a86ce6c`）前写入的节点缺该字段，存量用 `scripts/backfill_cold_fact.py` 回填（2026-12-23 已执行 1,021 条，重复执行幂等）。
- 日常巩固：`consolidate.py` 在建边后做桥接；孤立补扫优先单成员、最旧优先，候选预算
  `memory.neuron.orphanSweep`（默认 200 个），LLM 复核预算 `memory.neuron.orphanLlmPairs`（默认 40 对）；`llm_skipped` 时必须告警。
- 图清理：`reconcile_network` 删除无成员行或成员全部非 active 的神经元及其突触、成员行；有任一活跃成员则保留，清理数记 `inactive_neurons`。
- 日重放：预算 40 次 LLM 调用/天、20 分钟；推断边 `inferred=1`、权重 0.35、14 天未采纳撤销。
- 实体/事实：`entities`/`entity_mentions`/`memory_edges`；事实写入按 evidence 幂等，
  同一 evidence 不重复计 support；`category`/`slot`/`polarity`/`confidence` 存 v6 四列（同时镜像到 metadata）。

## 运维脚本（agent-gateway 仓 `scripts/`）

| 脚本 | 用途 |
| --- | --- |
| `memory_brain_migrate.py` | v1→v3 迁移（幂等，自动备份） |
| `memory_brain_backfill.py` | 稀疏码 / 实体事实回填（`--sparse --force`、`--entities --batch/--concurrency`） |
| `memory_network_backfill.py` | 全量建边或定向补边（`--pair-mode v3 --llm-pairs/--concurrency`；定向用 `--only-isolated/--member-max/--months/--limit/--run-tag/--skip-bridges`） |
| `memory_network_rollback.py` | 从备份整库恢复（先 DELETE 再导入） |
| `memory_centroids.py` | 用现役嵌入模型重算质心（`VACUUM INTO` 备份，`--dry-run`） |
| `memory_brain_eval.py` | 拓扑评估（孤立率、分量、直径、检索延迟） |
| `backfill_memory_anchors.py` | 锚点别名补齐、默认自我锚点、晋升与向量回填（自动备份，`--dry-run`） |
| `migrate_memory_self.py` | 自我锚点 v8 迁移：合并分裂自我锚点/身份别名并分类别名来源（自动备份，`--dry-run`、分页游标） |
| `backfill_memory_facts.py` | 事实四列分类、历史记忆事实抽取、实体归并审计（自动备份，`--dry-run`） |
| `backfill_fact_embeddings.py` | 强锚点事实嵌入预热/抽查：默认 dry-run 只读，`--apply` 前 `VACUUM INTO` 备份 `pre-fact-embeddings-*`，按模型身份与文本哈希跳过就绪事实，`--force` 重算，幂等 |
| `backfill_anchor_summaries.py` | 锚点画像摘要预热/回填/状态：默认 dry-run 只读，`--apply` 前 `VACUUM INTO` 备份 `pre-anchor-summary-*`，`--force` 全量重算，`--cursor` 分页，`--status` 输出 DB 统计，幂等 |
| `backfill_cold_fact.py` | 冷层节点 `metadata.fact` 从冷层 Qdrant `payload.content` 回填（默认 dry-run，`--apply` 前备份 `<db>.bak-<时间戳>`，按 `point_id`/`legacy_ids` 匹配，幂等） |
| `review_entity_merges.py` | 实体合并候选审查：`summary`/`list` 分页筛选、`approve`/`reject` 单条处理、`reject-blocked --apply` 批量拒绝确定性阻断候选（写入前自动 `VACUUM INTO` 备份为 `<stem>.pre-merge-review-<时间戳>.sqlite`） |

运维脚本经 gateway `core.config` 读取配置（显式 env 可覆盖 `QDRANT_PATH`、`QDRANT_URL`、`QDRANT_API_KEY`、`GATEWAY_HOME`、`EMBEDDER_MODEL`）；共享 Qdrant 模式下冷/热 collection 带 `t_<slug>_<sha256(tenant_id NUL root)[:8]>` 命名空间，取值优先级与 embedder 目录见 `contracts/config.json` 与 `contracts/memory.json`，禁止绕过统一入口另读配置文件。

## 生产基线（2026-11-12）

4301 神经元、21682 活跃边、孤立率 4.77%、平均度 10.08、1 个连通分量、直径 15；
实体覆盖 99.6%；5 跳 expand 0.76 ms。历史 facts 的 support 计数含重跑膨胀，暂无消费方。

## 打包与契约

- 提示词：`agent-gateway/src/agent_gateway/prompts/` 是唯一事实源，`package-utility.sh`
  会先删后拷到 `Sources/Gateway/prompts/`；仓内副本必须与源一致（含 `entity_extract.md`、
  `replay_sequence.md`）。
- 契约：`Sources/Gateway/` 下 19 个契约（`env, entries, graph, data, prompts, conventions, config, api, tools, graph-protocol, runtime, memory, proxy, quality, summarize, mesh, observability, storage, maintenance`）由打包脚本从 gateway 仓同步；`scripts/check-contracts.py` 覆盖现有消费端契约校验（含全渠道可观测性契约与旧 logging 字段派生/隐私策略/Swift `[llm]` 字段门禁），`scripts/gen-contracts.py --check` 校验 8 个生成器，`scripts/check-gateway-entries.py` 校验入口一致。
- 记忆快照：`agent-gateway/memory-snapshot/v1` 将 Qdrant 热层、`_archive` 与冷层一起导出到 `data/snapshots/memory`，采用 manifest + 分片 + sha256；verify/export/restore CLI 与 `/api/memory/snapshot/*` 端点由 `memory.json` 契约提供，embedder 模型目录来自 `memory.json` 的 `embedder.models`。
- 配置：`mcp.neuron.*` 与 `mcp.brain.*` 都由宿主写入 `agent-gateway.yaml`；
  `brain` 键（`pairMode`/`sparseFloor`/`attractor`/`forgetting`/`buffer`/`replay`/`semantic`）
  默认即生产推荐值，改用户 `config.yaml` 的 `mcp.brain` 后重启生效。
- 默认模板 `default-config.yaml` 中 `brain` 必须与 `neuron` 平级（`mcp.brain`），
  不能嵌在 `mcp.neuron` 下——宿主 `Codable` 只解码 `MCPConfig.brain`。
- 多租户（阶段 3）：记忆 schema v14 的 `scopes`/`networks`/scope 字段与 `owner_user_id` 按租户/用户身份隔离（无用户身份写入共享 self 返回 `scope_forbidden`），项目通过租户 `projects.json` 白名单绑定（`project_id`/`root`/`tenant_id`，不含 `scope_id`）；项目配置 `memory.scope`/`retrievalMode` 只影响作用域选择，跨 scope 提升走显式 promotion 与审计，宿主不直接编辑作用域数据。
