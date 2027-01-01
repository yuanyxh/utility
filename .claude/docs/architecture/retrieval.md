# 检索性能约定（2026-09-11）

> 从 `AGENTS.md` 分层迁出（2026-11-03），内容逐字保留。
> 检索实现主要在 agent-gateway 仓；本文件记录宿主侧与跨仓共同遵守的结论。

- **notes 关键词搜索禁止 subprocess**：`search_cold_layer` 曾对 notes 目录「每个文件 × 每个 token」各起一个 `grep` 子进程 —— notes 有 454 个 .md，实测 2.4s(N=1) / 4.5s(N=2) / 7.5s(N=4)，**随 token 数线性放大**，是 `recall` 的最大单项开销。改为 Python 原生 `str.lower()` + `in` 一次读文件匹配全部 token；snippet 由 `_notes_snippet` 复刻 `grep -inF -m 3` 的输出格式（`行号:行内容`）。等价性已对拍验证（文件集合 100% 一致，仅保留源行尾部空格的差异）
- **`_ensure_note_cache` 不做目录 mtime 快速跳过**：曾用「项目**根目录** mtime ≤ 缓存中 .md 的**最大** mtime」判断，两者语义不同（根目录 mtime 只在直接子项增删时变化）——改深层已有文件会被漏判为「未变」而**返回陈旧结果**（正确性缺陷），根目录有增删则触发全量重扫。现始终 walk + 逐文件 diff（实测 453 个 .md 仅 7ms），只对真正变更的文件做 embedding，且待嵌入文本合批推理（`_embed_in_batches`）；单文件的「删旧行 + 插新行」在同一事务内提交以保证原子性
- **查询嵌入走 `server_embed.embed_query` 共享 LRU**（容量 `EMBED_QUERY_CACHE_SIZE`，默认 64，`0` 关闭缓存）：同一轮 agent 常对同一 query 并行调用多个检索工具，此前各自独立嵌入（单条约 45ms）。返回的 ndarray **就是缓存对象本身，调用方只读**
- mem0 内部使用它自己的 embedder，不经过 `embed_query`，那一路无法共享
- `recall` / `_contradiction_check_hot` 不再传 `rerank=True`：`MEM0_CONFIG` 未配置 RerankerFactory 所需的 `reranker` 段，mem0 内部条件 `if rerank and self.reranker` 恒假，该参数是空操作，留着只会误导后来的读者
- **结果分层（2026-11-20，2026-11-26 修订）**：`results` 只含通过 floor 与 rerank 的已证实命中，可以为空、不填满 limit；低于 floor 与被维度过滤的行进入 `candidates`，各带 `reason`（`below_floor` / `filter_miss`），永不混入 `results`。**被 rerank 判负的行直接丢弃**，不再作为候选返回。below-floor 近失项与 strict 行一起送 rerank：判正且有空余名额时带 `promoted_candidate` 升格进 `results`，整次状态为 `weak_match`；无空位时仍作为 `below_floor` 候选返回。候选排序优先级 `below_floor` → `filter_miss`。状态为 `ok` / `weak_match` / `candidates_only` / `empty`（`weak_match` 表示命中是词法、关联上下文或 promoted 近失）。VM 真实副本 A/B：specific 精度 4.5%→8.6%，入口覆盖 21.8%→23.5%，基线已命中的 38 条零丢失
- **短查询词面救援（2026-11-21，补充上一条）**：交叉编码器对 ≤3 个空白分词的查询漂移 0.4~1.0，判负行若词面覆盖达标则带 `rerank_rescued` 回到 `results`：N≤2 需全覆盖、更长查询允许缺 1 个词（CJK bigram 会跨词边界）；ASCII 按词边界、CJK 按子串、排除停用词。救援行固定排在 rerank 通过行之后，不与 logit 混排；trace 记录 `rerank_rescued_count`。**结果中只要含任意救援行，整次检索状态即为 `weak_match`**，即使同时存在 rerank 通过行（2026-11-23 起）；recall 描述同步写明该条件。VM 真实副本 12/12 短查询补回 anchors，20 条不存在查询 0 anchors
- **trace 落 `related` 摘要（2026-11-25）**：trace payload 在 `related_count` 之外同时写入 `related` 列表（`id` / `layer` / `score` / `locator`），条数受 `related = related[:limit]` 约束；此前只有计数，无法复核关联项内容与排序
- **全量词面兜底（2026-12-16）**：新增 `LexicalMemoryArm`（`agent-gateway` 的 `services/retrieval/arms/lexical.py`），扫描 `memory_nodes` 活跃节点（按图层、归档/替代状态与 visibility 过滤），用 IDF 加权的原始关键词 + CJK bigram 匹配；分数封顶 0.60 低于 hot floor，只在语义候选不足时补位。词面命中被 reranker 判负时按既有救援机制保留并标记 `rerank_rescued`（状态 `weak_match`）。`SemanticArm` 同时查询 `entity_aliases`，别名命中仍需通过 `entity_hit` 边界校验
- **多租户检索模式（阶段 3）**：项目配置 `memory.retrievalMode` 取 `personal`/`authorized`/`global`（默认 `personal`，非法值回退），由 gateway 按当前身份 scope 过滤；`memory.scope` 为项目默认作用域（`personal` 解析为当前用户个人 scope，显式 scope 需同租户且可读/可写），非法值不生效；`scope_ids` 只读、写入需 `writable_scope_ids`，越权 `scope_forbidden`。宿主不自行放宽检索范围
- **检索并行度（2026-12-29）**：`run_query` 的多个 query variants、同一 `Stage` 内多个 arms 并行执行，结果按固定顺序合并；`_retrieve` 复用线程池并传播 scope filter contextvar；episode 展开按 seed 并行预取候选、关联边多 seed 并行查询邻居，排序与截断语义不变
- **wiki 三种检索模式与规则权威（P3）**：wiki 检索复用 gateway 的 `personal`/`authorized`/`global` 范围过滤，越权返回 `scope_forbidden`，不因模式切换扩大可读范围；分层规则编译为 wiki 规则页 claim，按层级权威与有效期裁决，低权威让位不删除、过期条目不进候选；候选池 500、返回上限 20，超限返回截断标记与游标。宿主不得自行放宽范围或绕过权威裁决
