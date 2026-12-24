# utility 与 agent-gateway 重复代码全仓排查报告

本文回答两个仓库中哪些代码零散重复、语义相近或逻辑同构，以及每一处的证据、影响与收敛方向。

排查日期：2026-12-23（UTC+8）。范围：utility 的 `Sources/`、`scripts/`、`Tests/`；agent-gateway 的 `src/agent_gateway/`、`scripts/`、`tests/`。证据级别均为 L1（静态文本与结构比对），未修改任何源码。下面按优先级从高到低统一排列，不再按仓库或模块分组。

## 结论摘要

两个仓库不存在备份代码文件，但存在大量功能重复，且集中在五个结构性原因：

1. 同构函数族散落：gateway 图解析器、配置读取器、记忆辅助函数、运维脚本各自复制辅助代码。
2. 默认值与契约清单双写：config schema 与运行时模块、conventions 与各 CLI 契约模块、Swift 归档与快照工具之间存在手写副本。
3. 双仓独立分叉：`check-overfitting` 整脚本相似度 0.91，且规则已经不一致；Swift 与 Python 各自实现一套记忆快照校验、LLM 重试策略。
4. 同模块内复制粘贴：gateway 快照导出有一段 14 行逐字重复块；MCP 工具参数、热层守卫、实体元数据恢复、热冷检索路径多处镜像实现。
5. Swift 侧工具函数重复：占位符正则、相对路径、SHA-256、文件统计、WKWebView 离屏渲染、翻译与 OCR 异步重载、进程守护装配各自重复。

程序化扫描统计：

| 扫描项 | 规模 | 命中 |
|---|---:|---:|
| Python 非嵌套函数 | 2202 个 | 652 对相似函数、174 个克隆簇 |
| Swift 函数 | 1847 个 | 537 对、121 个克隆簇 |
| 跨文件连续有效行（≥8 行） | 两仓源码/脚本/示例 | 141 段，多数为双语示例镜像 |
| 文件级相似度（≥0.45，排除测试） | 221 个 Python 文件 | 10 对 |

## 按优先级排列的发现

1. **[高] utility 与 gateway 各维护一份 `check-overfitting` 且已漂移**
   - utility `scripts/check-overfitting.py`（422 行）与 agent-gateway `scripts/check_overfitting.py`（440 行）整文件行相似度 0.91，`tracked_files`、`scan_file`、`scan_truncation`、`load_private_terms`、`_strip_comment`、`allow_prev_or_same`、`main` 均为同源复制。
   - 已出现的差异：utility 版本豁免 `GatewayMemoryContract.swift`、`GatewayConfigSchema.swift` 与 `Sources/Gateway/*.json`，并额外放行某个本机用户名路径；gateway 版本新增 `HISTORICAL_PATHS`、`MODEL_WHITELIST_CONTRACT`（`scripts/overfitting-whitelist.json`）与 `~/.config/utility` 路径规则，环境变量改为 `GATEWAY_OVERFITTING_*`。
   - 影响：两仓反过拟合门禁独立演进，扫不同仓得到不同结论。
   - 收敛方向：抽成共享实现，或保留同步副本并由一致性检查约束。

2. **[高] 实体元数据恢复与槽位冲突逻辑重复且已出现行为差异**
   - `src/agent_gateway/services/memory/entities.py` 中 `_reopen_fact_meta`（389–421）与 `_restore_edge_meta`（812–838）几乎逐字相同，但前者末尾经 `_apply_fact_meta(meta, columns)` 过滤列，后者直接 `json.dumps(meta)`，同一语义已出现列处理差异。`entity_merge._merge_v6_columns`（498）与 `entities._merge_fact_columns`（469）也是同类字段合并的两份实现。
   - `services/memory/entity_merge.py` 的 `_enforce_single_value_slots`（534）与 `scripts/reconcile_memory_facts.py:118` 的 `_resolve_subject_conflicts` 槽位冲突分组、排序、关闭逻辑同源，已分叉为不同关闭原因（`contradicted` vs `reconciled_conflict`）与不同 schema 兼容策略。
   - 影响：修复元数据恢复或冲突判定时容易只改一侧，造成静默数据差异。
   - 收敛方向：合并为共用的 `_reopen_meta(..., apply_columns=True)`；槽位冲突共用函数并按 `close_reason`、`dry_run` 参数化。

3. **[高] 配置默认值在 schema 与运行时多处复制**
   - **检索默认值**：`src/agent_gateway/core/config_schema.py:1124-1226` 的 `defaults` 63 项与 `src/agent_gateway/services/retrieval/tuning.py:16` 的 `_DEFAULTS` 54 项逐键逐值相同（54/54 完全一致），schema 仅多 9 项；`services/retrieval/pipeline.py:39-54` 的 `_DEFAULT_STOPWORDS` 又是同一列表的第三份拷贝。
   - **搜索引擎**：`config_schema.py:1232-1465` 的 `_add_search_keys` 手写 7 个引擎的 endpoint/home/parser/min_interval/warmup、cjk/latin 顺序与 runtime 三项默认值；`services/search/engine_config.py:45-100` 已有 `EngineSpec`、`DEFAULT_ENGINES`、`DEFAULT_ORDER`、`SearchRuntime` 同一份数据。
   - **质量评分**：`config_schema.py:411-505` 手写 `quality.*` 默认值；`services/quality/config.py:44-79` 的 `LlmConfig`、`RuleConfig`、`CacheConfig`、`ObserveConfig` dataclass 默认值逐项相同。
   - 影响：schema 给宿主/设置页展示的默认值与实际运行时默认值各改各的。
   - 收敛方向：检索、搜索、质量默认值均从运行时配置模块导出为唯一来源，schema 不再手写字面量。

4. **[高] 图索引解析器 6 个文件复制约 19 个 tree-sitter 辅助函数**
   - 位置：`src/agent_gateway/services/graph/parsers/`。
   - 5 份逐字相同：`_text`、`_compact`、`_position`、`_named`、`_same_node`（java/kotlin/python/swift/typescript；objc 另有 `_compact`）。
   - 4 份 `_add_symbol` 相似度 0.99–1.00（java:178、kotlin:268、swift:229、typescript:241）；3 份 `_header` 逐字相同（java:173、kotlin:202、swift:181）；`_body_start` kotlin:185 与 swift:167 相似度 0.97；`_add_import` java:198 与 swift:217 相似度 0.82。
   - 4 份 `parse` 相似度 0.96–0.99（java:393、kotlin:422、python:404、swift:420）；`_add_type_refs` 3 份 0.90–0.92；`_call_receiver` 3 份 0.81–0.88。
   - 整文件行相似度：`swift.py` 与 `kotlin.py` 365 行对 365 行达到 0.59；`_visit` 126 行与 163 行结构相似度 0.80。
   - 影响：通用修复需要改 4–6 处，遗漏会造成各语言索引行为不一致。
   - 收敛方向：增加 `parsers/_tree_sitter_common.py`，收敛通用节点、位置、符号辅助与 `parse` 入口骨架，各语言只保留语法差异。

5. **[高] 备份逻辑四种写法**
   - 迁移前备份：`src/agent_gateway/services/memory/store.py:447-538` 的 `_backup_before_upgrade_v5` 至 `v9` 五个函数逻辑逐字相同，仅版本阈值与 `pre-vN` 前缀不同。
   - 脚本 `_backup()`：`backfill_fact_embeddings.py:17`、`backfill_memory_anchors.py:254`、`backfill_memory_facts.py:75`、`migrate_memory_self.py:17`、`reconcile_memory_facts.py:26`、`review_entity_merges.py:24` 六份骨架相同，仅前缀、备份目录参数与 timeout 5/10 秒不同。
   - 内联 VACUUM INTO：`memory_centroids.py:66`、`memory_edges_v4.py:115`、`backfill_project.py:92`。
   - 另一种写法：`backfill_cold_fact.py:155` 使用 `shutil.copy2` 写 `<db>.bak-<ts>`，与其他备份的一致性策略不同。
   - 影响：新增迁移或回填脚本会继续复制；命名与一致性策略持续分叉。
   - 收敛方向：在 memory 层提供统一 `backup_sqlite(path, prefix, *, timeout=5.0, backup_dir=None)`，`store.py` 用 `(version, prefix)` 表驱动调用。

6. **[高] MCP 工具签名与热层守卫成组重复**
   - `src/agent_gateway/services/mcp/server_tools.py`：`remember`（74–211，138 行）与 `remember_batch`（214–326，113 行）的 `episode_id`、`project`、`task`、`subsystem`、`task_type`、`ticket`、`language`、`interaction`、`session_id`、`role` 共 10 组 `Annotated[..., Field(description=...)]` 逐字重复；`recall`（约 330 行起）又重复 `project`、`ticket`、`language`、`task_type`、`role` 的枚举 Literal。
   - `src/agent_gateway/services/mcp/server_memory.py`：5 处相同的热层未就绪守卫（154、181、729、812、884），均为 `if not await ensure_hot_memory(): return [TextContent(type="text", text=dumps({"error": ERR_HOT_LAYER_NOT_READY, "retry_after_seconds": HOT_INIT_RUNTIME_COOLDOWN}))]`。
   - 影响：新增维度或枚举需同步 3 个工具签名；热层错误响应结构改动要改 5 处。
   - 收敛方向：公共维度参数抽成工厂函数或共享类型；新增 `_require_hot_memory()` 返回错误响应或 `None`。

7. **[高] 记忆快照校验在 Swift 与 Python 各实现一套**
   - Python：`src/agent_gateway/services/memory/snapshot.py` 的 `_embedder_identity`（77）、`_manifest_*`（547–583）、`_check_manifest_header`（373）、`_check_manifest_structure`（424）、`validate_snapshot`（1483）。
   - Swift：`Sources/Core/Archive/MemorySnapshot.swift:53-296` 的 `MemorySnapshotValidator` 重写 manifest 必需字段、schema/version、`status == complete`、embedder model/tag/dims/identity、collection store/name/vector_config、分片计数、总点数、`collection_names`、flat shards 校验；3–52 行同时手写字段名与 CodingKeys。
   - 影响：两侧规则必须人工同步，新增字段时可能拒绝合法快照或放行旧格式。
   - 收敛方向：以 gateway 为权威，Swift 只做文件存在性与路径检查后调用 `memorySnapshot validate` CLI，或由契约生成 manifest 模型。

8. **[中高] 契约字段清单在 conventions 与各契约/服务模块重复**
   - `core/conventions.py` 已是唯一来源，但 `cli/quality_contract.py:264-308` 的 `quality_score.fields`、`quality_batch.fields`、`health.quality_fields` 分别逐字复制 `conventions.py:666-690` 与 `:779-787`。
   - `cli/runtime_contracts.py:62-71` 的 graph 日志 fields 与 `conventions.py:691-700` 相同；`cli/memory_contract.py:315-324` 的 schedule 日志 fields 与 `conventions.py:736-745` 相同，`services/mcp/server.py:1497-1506` 又复制到 `/api/memory/schedules` 响应的 conventions 块。
   - `cli/memory_contract.py:359-367` 的 embedder 身份字段与 `services/memory/snapshot.py:84-92` 的 `_embedder_identity` 字段一致但各自手写。
   - 影响：契约字段增改时，conventions 与导出契约或运行时接口可能不同步。
   - 收敛方向：各模块从 `conventions.py` 常量或函数取得字段列表，禁止再写字面量数组。

9. **[中高] 快照导出内部存在逐字复制块**
   - `src/agent_gateway/services/memory/snapshot.py:978-1007`：`if manifest is not None:` 与 `else:` 两个分支各含完全相同的 14 行客户端初始化循环（979–992 与 994–1007）。
   - 同文件还有 6 处重复的 `_atomic_write_json(target / MANIFEST_NAME, manifest)` 与状态字段更新（1050、1190、1195、1203、1211、1221）。
   - 影响：client 初始化条件后续为某一分支加逻辑，会导致恢复路径与新建路径行为分裂。
   - 收敛方向：客户端初始化移到 `if/else` 之前只执行一次；manifest 写盘统一 helper。

10. **[中高] utility 生成/检查脚本入口骨架重复**
    - `scripts/gen-config-schema.py`、`gen-conventions.py`、`gen-domain-contracts.py`、`gen-graph-protocol.py`、`gen-memory-contract.py`、`gen-runtime-contract.py`、`gen-tool-catalog.py` 的 `require_contract_version` 7 份逐字相同（行号 36、143、38、29、25、25、25）。
    - 7 份 `main()` 同为 `--contract/--output/--check` 骨架（读取契约、`render()`、漂移比对、写文件），相似度 0.92–1.00；`resolve_contract` 在 6 个 gen 脚本中重复。
    - `scripts/check-contracts.py`、`check-data-contract.py`、`check-gateway-entries.py`、`check-graph-contract.py`、`check-prompts-contract.py` 的薄包装 `main()` 同构（0.63–0.99），`contract_checks.py` 已有共享模块但未收敛入口；`check-l10n-contract.py:61` 与 `contract_checks.py:259` 的 `swift_accessor` 逐字相同，`check-l10n-contract.py:53` 与 `gen-l10n.py:126` 的 `placeholders` 重复。
    - 影响：契约版本规则与 `--check` 语义修改要改十余处。
    - 收敛方向：新增 `scripts/contract_cli.py`，提供 `require_contract_version`、`resolve_contract_path`、`run_generator` 与 `run_checker`。

11. **[中高] gateway 运维脚本通用辅助重复**
    - 6 份 JSON-RPC 调用：`scripts/calibrate_thresholds.py:34`、`e2e_recall_shapes.py:81`、`episode_generalize.py:278`、`episode_sandbox.py:40`、`eval_retrieval.py:29`、`export_annotation_set.py:150` 的 `call_tool/call`，相似度 0.83–0.95。
    - 4 份 HTTP 会话与请求：`eval_rank_signals.py:38,52`、`known_item_eval.py:35,49`、`export_judge_batch.py:25,39`、`memory_network_e2e.py:219` 的 `post`、`open_session` 逐字相同；`eval_rank_signals.py:88` 与 `known_item_eval.py:90` 的 `score` 逐字相同；`memory_brain_ab.py:145`、`memory_brain_eval.py:19`、`quality/store.py:374`、`retrieval/gate/calibrate.py:28` 共 4 份 `_percentile`。
    - `reconcile_memory_facts.py:19`、`review_entity_merges.py:17`、`repair_memory_graph.py:35` 三份 `_default_db` 逐字相同；`backfill_cold_fact.py:52,76` 与 `backfill_memory_fact.py:58,82` 的滚动读取同构。
    - 影响：脚本不在 wheel 分发范围内，靠复制粘贴维护，接口或路径约定变更需逐个追改。
    - 收敛方向：新增 `scripts/_common.py` 收拢 JSON-RPC、HTTP session、percentile、默认 DB 与 Qdrant 滚动扫描。

12. **[中] LLM 传输稳定性双语言镜像实现**
    - Swift `Sources/Core/LLMCallPolicy.swift:8,55,93`（`LLMFailureKind`、`LLMRetryPolicy`、`LLMCallLog`）与 `Sources/Core/PromptManager.swift:152` `composeUserPrompt`。
    - Python `src/agent_gateway/llm/client.py:80,118,302`（`FailureKind`、`RetryPolicy`、`compose_user_prompt`）与 `_run_sync_chat`/`achat` 内的重试、分类与结构化日志。
    - 影响：文档要求跨语言对齐，但两侧独立实现；失败分类、重试预算或日志字段调整时容易只改一边。
    - 收敛方向：可枚举的失败类型、重试上限与日志字段收进契约并由两侧生成。

13. **[中] 配置读取与数值转换辅助函数成组重复**
    - `_cfg_int/_cfg_float`：`core/settings.py:64-124` 内有 `_raw_cfg_int`、`_raw_cfg_float`、`_cfg_int`、`_cfg_float`；`services/memory/forgetting.py:12`、`strength.py:17,27`、`services/summarize/constants.py:23,33` 各复制一份。
    - 其他转换器：`core/config.py:407` `_coerce_int`、`services/retrieval/tuning.py:125` `int_value`、`services/quality/config.py:111,119` `_as_int/_as_float`、`services/mcp/server_rest.py:103,110` `_optional_int/_optional_float`、`core/types.py:82,88` `require_int/require_number`。
    - `core/config.py` 内 4 份 proxy 文本访问器（`proxy_providers_text` 453、`proxy_client_accel_text` 512、`proxy_client_text_text` 532、`proxy_output_filter_text` 574）均为 env 优先否则 `json.dumps(payload)`；`memory_protect_importance`（608）、`memory_max_summaries`（631）、`memory_max_summaries_per_episode`（641）同模式。
    - 影响：空串、布尔、NaN、非法值的回退行为在不同模块不完全一致。
    - 收敛方向：`core` 增加统一数值读取与夹取工具，proxy/memory 访问器收敛为公共包装。

14. **[中] LLM 客户端同步与异步路径复制同一套重试循环**
    - `src/agent_gateway/llm/client.py`：`_run_sync_chat`（553–636，84 行）与 `achat`（731–805，75 行）重复配置检查、请求体构造、超时解析、`for attempt` 重试循环、成功/重试/失败日志与 `delay_after` 等待，仅传输层与 `time.sleep`/`asyncio.sleep` 不同。
    - `chat`（639）与 `chat_result`（680）是薄封装，可接受；重复主体是重试循环。
    - 影响：重试次数、日志事件、失败分类改动要同步两份循环。
    - 收敛方向：抽出 `_run_attempts(attempt_fn, ...)`，同步/异步各自传入单次调用与 sleep 函数。

15. **[中] 热冷两层镜像实现成对出现**
    - `services/retrieval/arms/recall.py` 的 `_expand_hot`（773–848）与 `_expand_cold`（851–925）几乎逐行同构；`services/retrieval/rebuild.py` 的 `_rebuild_cold`（356–433）与 `_rebuild_hot`（436–533）共享创建临时集合、分页 scroll、截断嵌入、批量 upsert、替换与失败清理骨架；`services/retrieval/autocalibrate.py` 的 `_hot_samples`（71–109）/`_cold_samples`（144–171）、`_hot_search`（112–141）/`_cold_search`（174–192）成对结构相近。
    - `services/memory/anchor_validation.py` 的 `validate_sync`（183–210）与 `validate_async`（213–255）重复分块、构造 prompt、调用、解析 verdict、汇总失败的完整循环。
    - 影响：修召回扩展边界、重建失败清理或锚点校验容错时必须改两处；冷热层行为可能漂移。
    - 收敛方向：为 store 差异抽适配器（client/collection/content 字段/保留条件），共享上层循环；`validate_async` 复用同步解析阶段。

16. **[中] Swift 进程管理器重复装配与前置检查**
    - `Sources/MCP/MCPProcessManager.swift:190` 的 `ensureDaemon` 与 `Sources/MCP/TokenProxyManager.swift:152` 的 `ensureDaemon` 都重复 `PythonDaemon.Config` 字段装配、`onStateChange`/`onMaxRestarts` 回调接线与 `applyDaemonState` 状态映射。
    - `TokenProxyManager.swift:81` 的 `start` 与 `:112` 的 `forceRestart` 都重复「enabled 检查 → classifierConfigError → upstreamURL 非空 → ensureDaemon → 启动/重启」链路。
    - 影响：`PythonDaemon.Config` 新增字段或状态语义调整需要每处同步；start/forceRestart 校验条件容易漂移。
    - 收敛方向：抽 `PythonDaemon.makeConfig(...)` 公共构造；`TokenProxyManager` 抽 `validatedDaemon()`。

17. **[中] Swift 占位符、路径、哈希、统计等小工具重复**
    - 占位符：`Sources/Core/PromptCatalog.swift:142` 与 `Sources/Core/PromptManager.swift:341` 的 `placeholders(in:)` 逐字相同；正则模式在 `PromptCatalog.swift:71` 与 `PromptManager.swift:409` 各定义一次。
    - 相对路径：`Sources/Core/Archive/ArchiveExternal.swift:64` 与 `ConfigArchive.swift:896` 的 `relativePath` 逐字相同。
    - SHA-256：`Sources/App/Setup/SetupInstaller.swift:269` 与 `ConfigArchive.swift:904` 同一流式实现。
    - 文件统计：`ConfigArchive.swift:873` 的 `stats(of:)` 与 `Sources/App/Export/ExportModel.swift:130` 的 `size(of:)` 目录枚举与字节累加同构。
    - 影响：文件枚举、跳过符号链接、哈希分块大小等边界改动要重复修改。
    - 收敛方向：新增 `Sources/Core/FileSupport.swift` 或复用现有工具，统一 `relativePath`、`sha256`、`directoryStats`、占位符正则与解析。

18. **[中] Swift 配置合并与配置清洗重复**
    - 合并：`Sources/Core/ConfigValue.swift:290` 的 `merging(_:dynamicMapPaths:path:)` 与 `Sources/Core/GatewayConfigWriter.swift:183` 的 `merge(_:_:)` 均为递归按 object 键合并，后者是去掉 dynamicMapPaths 的简化版。
    - 读写/清洗：`ConfigArchive.swift` 的 `sanitizedConfig`（793）、`sanitizedGatewayConfig`（804）、`rewriteConfigPaths`（418）、`rewriteQdrantPath`（446）重复「读取文件 → 解析 YAML/JSON 对象 → 修改 → 序列化写回」。
    - 影响：合并语义（空对象、数组覆盖、dynamic map 路径）存在两份，配置写回行为可能不一致。
    - 收敛方向：`GatewayConfigWriter.merge` 改调 `ConfigValue.merging(_, dynamicMapPaths: [])`；归档侧抽统一读写包装。

19. **[中] Swift 记忆快照操作成对同构**
    - `Sources/Core/Archive/MemorySnapshot.swift` 的 `exportViaCLI`（436）与 `restoreViaCLI`（461）、`exportViaServer`（503）与 `restoreViaServer`（540）分别成对同构；后两者重复解析端口、拼 URL、`postJSON`、处理 unreachable/response 错误流程；`serverPort`（596）与 `PortProbe.recordedPort`（`PortProbe.swift:51`）同构读取 runtime 状态文件。
    - `export`（343）与 `restore`（370）在 CLI 失败且错误码为 `snapshot_locked` 时回退 server，逻辑对称。
    - 影响：快照协议增加字段或错误码时需分别改导出/恢复两路；CLI 与 server 错误映射需同步。
    - 收敛方向：抽 `runSnapshotCLI(command:arguments:configDir:)` 与 `postSnapshotServer(endpoint:body:config:configDir:)`。

20. **[中] Swift 翻译与 OCR 回调/异步重载复制**
    - `Sources/Translation/Translator.swift` 的回调版与 async 版 `translate`（91、127）重复空文本检查、`ai.apiKey` 校验、`OpenAIClient` 构造、`runWithRetry` 调用与请求构造；async 版实质是回调版包进 continuation 后重写准备逻辑。
    - `Sources/Translation/OCRService.swift` 的回调版与 async 版 `recognizeText`（90、105）重复 `VNRecognizeTextRequest`、结果拼接、`configure(request)`、`VNImageRequestHandler`；`mouseDragged`（290）与 `mouseUp`（300）重复选区矩形计算。
    - 影响：翻译重试策略或 OCR 配置改动需同步两个重载；async 与回调可能偏离。
    - 收敛方向：async 版桥接回调版一次；OCR 抽 `makeTextRequest(completion:)` 与 `selectionRect(from:to:)`。

21. **[中] Swift 离屏 WebKit 加载器重复**
    - `Sources/CLI/WebSearchCommand.swift` 的 `GoogleSearchProbe`（init 49–，`navigationFailed` 160）与 `Sources/Render/OffscreenPageRenderer.swift`（init 49–，`navigationFailed` 217）重复创建 `WKWebViewConfiguration`、隐藏 `NSWindow`、挂载 webView、`WKNavigationDelegate` 的 `didFail`/`didFailProvisionalNavigation` 转发与 `NSURLErrorCancelled` 过滤；后者注释写明「modelled on `GoogleSearchProbe`」。
    - 影响：WebKit 离屏保活、超时结束、窗口清理、错误映射各自维护两套。
    - 收敛方向：抽共享离屏 WebView 宿主基础设施（隐藏窗口 + webView 生命周期 + 导航错误规范化）。

22. **[中低] 质量与代理模块辅助函数重复**
    - `services/quality/service.py:208` 的 `_log_status` 与 `services/quality/store.py:362` 的 `_status` 逐字相同；`services/quality/service.py:232` 的 `_filter_types` 与 `services/mcp/server_rest.py:138` 的 `_filter_types` 语义相同；`services/quality/engines.py:204` 的 `_parse_category` 与 `:224` 的 `_parse_form`、`quality/config.py:111/119` 的 `_as_int/_as_float` 同构。
    - `services/proxy/proxy_normalize.py:33`、`proxy_output_filter.py:54`、`proxy_tool_output_dedup.py:35` 都是「content 为字符串或 text block 数组时取文本」；`proxy_output_filter._set_text`（69）与 `proxy_tool_output_dedup._set_tool_result_text`（52）都是保留壳只替换 content；`proxy_output_filter._set_text` 注释仍引用已不存在的 `proxy_skill_dedup`。
    - `proxy_client.py:104` 的 `load_client_text` 与 `proxy_claude_classifier.py:113` 的 `load_client_accel` 重复 JSON 解析失败回退流程。
    - 影响：低，但扩展协议字段时容易出现只更新其中一类 helper。
    - 收敛方向：文本块读写放 `proxy_normalize.py` 统一出口；质量状态与类型清洗各留一份。

23. **[中低] gateway 其它成组重复**
    - `services/graph/store.py` 的 `replace_graph`（228–299）与 `replace_file`（301–369）重复 files/symbols/edges/unresolved 的 `executemany` 语句（260–268 与 326–334、277–287 与 343–353 字面量逐字相同）。
    - `services/summarize/storage.py` 的 `pending_cold_syncs`（145）与 `cold_sync_dead_letters`（245）、`_bump_cold_sync_attempt`（207）与 `record_kw_fail_attempt`（292）、`_clear_cold_sync_pending`（194）与 `clear_kw_fail`（332）分别是读账本、累加迁移死信、清理的同一套模式；`entity_merge.py` 的 `record_merge_candidate`（371）与 `record_merge_rejection`（438）同构。
    - `services/memory/network.py` 的 `upsert_neuron`（114–158）与 `ensure_neuron`（191–223）重复同一组 13 列插入字段（142–156 与 207–221 字面量逐字相同）；`memory/archive.py` 的 `get_archived_payload`（129）、`restore_archived_point`（270）、`update_archived_payload`（309）、`delete_archived_point`（330）重复 client 解析与存在性判断，`relocate_archived_points`（194–267）与 `rollback_relocated`（385–463）是方向相反的同一搬运骨架。
    - `cli/` 下 `mesh_contract.py:61`、`proxy_contract.py:133`、`quality_contract.py:45`、`summarize_contract.py:72`、`memory_contract.py:62` 的 `_config_ref/_config_key` 同构；`anchors.py:87`、`facts.py:113`、`network_build.py:463`、`mcp/server.py:356`、`memory_network_diag.py:17` 是同类 ISO 时间解析；`anchor_rejudge.py:27`、`anchors.py:860`、`entity_merge.py:112`、`network_build.py:727`、`backfill_memory_facts.py:143`、`reconcile_memory_facts.py:44` 等 10 余处是同类 JSON 字典兜底；`eval_rank_signals.py` 与 `known_item_eval.py` 整文件行相似度 0.54。
    - 影响：同源逻辑分散，修复一致性差。
    - 收敛方向：按通用辅助、账本读写、SQL 写入、归档访问分别抽公共函数。

24. **[低中] Swift 安装检查、选择面板、状态文案等小函数族**
    - `Sources/App/Setup/SetupProbe.swift` 的 `xcodeItem`（140）、`homebrewItem`（159）、`pythonItem`（172）、`tmuxItem`（185）、`gatewayItem`（204）均为同型探测；`rerankerItem`（49）与 `embedderItem`（225）几乎相同。
    - `Sources/App/SettingsModel.swift` 的 `mcpBinding`（108）、`proxyBinding`（120）、`proxyClientAccelBinding`（132）、`proxyClientTextBinding`（148）均为可选配置段绑定构造。
    - `Sources/App/Export/ExportSheet.swift:143`、`Settings/SettingsComponents.swift:203,214`、`Setup/SetupImportView.swift:163,173,183` 重复配置 `NSOpenPanel`/`NSSavePanel`；`Sources/Scanner/Graph/GraphIndexerClient.swift` 的 `prepare`（89）、`removeFile`（106）、`sync`（125）、`status`（142）重复请求构造与 `first.ok` 校验；`SubTerminalPane.swift` 与 `WorkspaceSidebarView.swift` 的表格初始化与选择回调高度相似，`TerminalHostView.attach`（43）与 `SubTerminalPane.attach`（71）重复挂载逻辑。
    - `Sources/Workspace/WorkspaceManager.swift` 的 `removeWorkspace`（295）、`closeSubSession`（385）、`removeReference`（697）、`apply`（791）重复维护 `subSessionIDs`/`selectedSubSessionID`；`MenuBarManager.swift:213,305` 的状态文案与 `AppDelegate.swift:178,190` 的启动守卫同型；`TaskStateDB.swift:27,38`、`InternalTasks.swift:8,24,36,54`、`PythonScriptRunner.swift:142,157,174,183` 同为样板；`RSSDigestRender.swift` 的 `parseFiltered`（200）与 `parseFailed`（238）镜像解析，`RSSDigestService.swift:1067,1079` 有两个 `filteredEntry` 重载；`ConfigValue.swift:681-850` 三个编码容器重复数值重载。
    - 影响：改动量小但影响面分散。
    - 收敛方向：按文件工具、面板工具、请求包装、工作区状态不变量分别收敛。

25. **[低] 测试夹具与测试用例重复**
    - `tests/test_anchor_recall.py:37` 与 `test_anchor_tools.py:35` 的 `_seed`；`test_anchors.py:20` 与 `test_entity_merge.py:17` 的 `_add_entity`；`test_mesh_models/registry/router.py` 三处 `make_card`；`test_mcp_http_surface.py:39` 与 `test_mcp_server_wiring.py:44` 的 `_payload/_as_object`；`tests/graph/test_regressions.py:27` 与 `test_resolver.py:16` 的 `_index`；`test_minod_serve.py:20` 与 `test_ports_daemon.py:21` 的 `_free_port`。
    - 同构测试：`tests/test_anchor_validation.py:1468,1517,1588,1668`、`tests/test_entity_merge.py:121,166,416,461,648`、`tests/test_search_runtime.py:44,71,107`。
    - 影响：夹具维护分散；用例参数化后更易阅读。
    - 收敛方向：收进各目录 `conftest.py` 或参数化表。

## 已排除的受治理副本

- `Sources/Gateway/*.json`、`Sources/Gateway/prompts/`：由 `scripts/gen-contracts.py`、`gen-l10n.py` 等生成或同步，校验工具约束一致；`prompts/` 与 wheel 被 `.gitignore` 忽略。
- `Sources/Core/GatewayConfigSchema.swift`、`GatewayMemoryContract.swift`、`GatewayDomainContracts.swift`、`GatewayGraphProtocol.swift`、`GatewayRuntimeContract.swift`、`GatewayToolCatalog.swift`、`ProtocolConventions.swift`、`L10nKeys.swift`：文件头标注生成来源。
- `examples/zh-Hans/MCP/Skills/**` 与 `examples/en/MCP/Skills/**`：受 `scripts/check-examples-parity.py` 约束的双语镜像，不属于问题。
- `scripts/contract_checks.py` 与 gateway `cli/contracts.py`：生产方导出与消费方校验的对偶职责，不是重复实现。

## 验证边界

- 全部结论来自 AST/词法归一化、连续行窗口、文件相似度扫描与人工阅读源码，证据级别 L1；未运行测试，未修改源码。
- 相似度分数用于定位候选，不等同于必须合并；是否收敛需结合模块边界与契约所有权决定。
