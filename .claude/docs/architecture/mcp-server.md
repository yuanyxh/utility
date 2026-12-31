# MCP 服务（gateway-edge / memory-worker / scheduler-worker）

> Python 源码在独立仓 `agent-gateway`（`src/agent_gateway/`）；本仓只有 Swift 宿主与打包时的 wheel。

> 从 `.claude/CLAUDE.md` 分层迁出（2026-10-18），内容逐字保留。
> 修改对应模块前先读本文件；CLAUDE.md 只保留必须遵守的不变量。

### 多角色进程与边界
- 宿主 `GatewayProcessSupervisor` 按 `memory-worker` → `scheduler-worker` → `gateway-edge` 顺序启动，每个角色独立崩溃重启；`PythonDaemon` 支持 HTTP（edge）/ UDS IPC（worker）/ 注入式健康探测
- `gateway-edge` 只做外部 MCP/REST/Mesh 协议、租户解析与无状态能力（LLM/提示词/read_url/search/quality），记忆/检索/图/锚点/快照/归档/调度经 IPC 转发到 worker；禁止 edge import 领域存储
- `memory-worker` 持有每租户 `MemoryRuntime`/`MemoryService` 与单 active 锁（`<tenant_root>/run/memory-worker.lock`），socket `<tenant_root>/run/memory-worker.sock`（路径超过 100 字节时按 `python-runtime.md` 的回退规则派生成 `/tmp/agent-gateway-<uid>/...`，宿主与 gateway 同算法）；`scheduler-worker` 持有租约调度与 `schedule_status`
- 只读 SQLite 连接统一经 `core/db.connect_readonly`：先尝试 `mode=ro` 并实际探测（统一设置 `PRAGMA query_only=ON`）；失败时仅当无 pending `-wal` 且无 `-journal` 才尝试 `mode=ro&immutable=1`；存在 pending `-wal` 且回退仍失败时，把主库与 `-wal` 复制到临时目录后只读打开，禁止落回普通读写连接
- 以下 server.py 内容描述记忆与工具协议语义，实现已迁至 edge/worker；旧单进程 `services/mcp/server.py` 已移除

### MCP Python 服务（gateway-edge / worker）
- mem0 热层（`Memory.from_config`）使用 Qdrant 本地存储 + fastembed 嵌入
- Qdrant 冷层独立集合 `knowledge_base`
- **embedder 维度由 fastembed 元数据解析**（`server_embed.resolve_embedder_dims()` 读 `TextEmbedding.list_supported_models()` 条目的 `dim` 字段；不同模型维度不同），查不到/字段不可用才回退 `384` + warning。**Swift 不参与注入维度**：维度是模型固有属性，另建一份「模型名 → 维度」映射必然与真实值漂移。元数据字段名（`model`/`dim`）提为常量——那是**外部库的字段名**，库改名时要一处红，而不是各处静默取不到、全体回退兜底
- **启动时校验冷层集合维度**：集合维度**首次创建即固定**，换模型后旧向量与新查询向量不可比，Qdrant 报 dimension 错误，而 `search_cold_layer` 把异常吞成一条 warning → 表现为「冷层检索静默失效、用户只觉得结果变少」。现在不一致即 `logger.error` + 处置建议（改回原模型 / 删集合按新维度重建并全量重扫）并**禁用冷层**（`qdrant = None`；其余 qdrant 用法均有 `if qdrant` 守卫，热层与项目检索照常）。降级而非拒绝启动：MCP 服务还承载热层记忆与项目检索，为一个冷层维度不符让整体不可用，损失大于收益
- 热层初始化含 PostHog 遥测 SSL 握手，双重禁用：模块级 `posthog.disabled = True` + 环境变量 `MEM0_TELEMETRY=False`（后者更关键——mem0 的 `AnonymousTelemetry` 创建独立 PostHog 实例，不受 `posthog.disabled` 影响）
- 热层惰性初始化：不在模块加载阶段执行，由 `_ensure_hot_memory()` 在首次工具调用时触发
- `FASTEMBED_CACHE_PATH`（注意不是 `FASTEMBED_CACHE_DIR`）是 fastembed 读取的环境变量名，由宿主首启安装器与 gateway 配置 `memory.embedder.cacheDir` 共同提供；`contracts/env.json` 校验注入点
- `MEM0_CONFIG["embedder"]["config"]` 不支持 `cache_dir` 参数（`BaseEmbedderConfig` 不接受），依靠 `FASTEMBED_CACHE_PATH` 环境变量让 mem0 内部 fastembed 找到已有缓存
- `tool_resource` 工具返回已注册 skill 的附属资源：path 必须位于 `references`/`agents`/`scripts` 之下，双重校验——normpath 语法层挡 `../` 穿越 + realpath 语义层解析 symlink 后仍须位于 skill 目录真实路径内（防附属目录内 symlink 指向外部文件泄露），读取用 realpath 结果避免 TOCTOU
- `websearch_engine` 是内置工具（`web_search.py`），不再走 Skill 层：多引擎级联（Bing/Google/搜狗/360/百度/Marginalia/Brave/DDG）、按查询语言选顺序、按引擎限流 + 连续失败冷却；可选抓取前 N 页并转 Markdown、按页与总量限长。旧 `websearch-fallback` skill 已移除，页面内容不再以 HTML 返回
- **`usage_cost` 工具（2026-12-27）**：edge 本地工具；参数 `date`（`YYYY-MM-DD`，默认所选时区今天）、`timezone`（IANA 名，默认系统当前时区）、`days`（非负整数，默认 `0` 仅当天；`N` 表示从截止日期往前数 `N` 天到截止日期，含首尾）；调用 `services/usage/cost.usage_cost_for_day` 按「提供方（`route_tier`） + 上游真实模型」聚合用量与计算费用（计价规则 `models[]` 含 `provider`、`model`、`formula`），返回 `days`、`date`、`startDate`、`endDate`、`currencySymbol`、`pricingValid`、`totals` 与 `models`（每项含 `provider`、`model`；未配置对应公式的提供方与模型 `priced=false`、`cost=null` 且不计入合计）。使用当前租户与请求作用域过滤；与 token-proxy 共享同一数据库路径读取只读连接
- **工具进度走官方 `notifications/progress`**（2026-11-12）：工具函数加 `ctx: Context` 参数由 SDK 注入并从 inputSchema 剔除；处理器内调 `ctx.report_progress(progress, total, message)`。同步工作线程（`asyncio.to_thread`）里的进度必须用 `run_coroutine_threadsafe` 回事件循环，回调异常全部吞掉，值单调递增、完成即停。首个接入的是 `websearch_engine`（searching → N results → fetched k/N）
- ⚠️ **MCP 服务必须 `json_response=False`**：JSON 单响应没有 SSE sink，`report_progress` 执行正常但通知被静默丢弃；2026-11-12 实测客户端零进度事件，改 SSE 后逐条到达
- **请求级 trace_id（2026-11-20）**：`_dispatch_tool` 生成 `rt_…` 并绑定 contextvar，既有 `tool_call ... trace_id=` 日志行；检索 pipeline 必须用 `trace.current_or_new()` 继承，禁止在 pipeline 内另生成——否则同一次工具调用的日志与 retrieval JSONL 无法 join。`websearch_engine`/`read_url` 走 `_record_web_trace`，返回值里的 `trace_id` 与日志同源。
- **级联硬超时与并行是通用配置**（`search.runtime`，env 覆盖 `GATEWAY_SEARCH_RUNTIME`）：`timeoutSeconds` 是整轮搜索的硬上限，每次 HTTP/subprocess 调用的 timeout 都 clamp 到剩余预算，超时引擎记 `skipped_budget`；`parallel` 打开后按 `concurrency` 并发调度全部引擎。规则对所有引擎与外部 provider 一视同仁，代码里不得按 provider 名特判（`all_failed` 的 known 集合也走 `_PARSERS`/`_PROVIDERS`）
- **Google 是外部 provider，不在代码里**：Google 由配置 `search.providers.google`（命令模板，`_run_provider` 执行）注入，代码中无 `utility websearch` 子命令、无 `UTILITY_BIN` 定位。`google.com/url?q=` 跳转仍由 `_resolve_google_jump` 解析：先取 `q`，否则发一个不跟随重定向的 GET 读 `Location`
- CJK 查询按 bigram 匹配，覆盖本就低于 ASCII 词，故阈值单列 `search.cjkMinScore`，与 `search.minScore` 并用（默认值由标定/配置提供）；两者读取 `agent-gateway.yaml` 的 `retrieval.*` 配置
- **三层拆分**：`services/search/engines.py`（引擎与排序）→ `services/fetch/http.py`（UA/代理/限流/重试/解压）→ `services/markdown/html.py`（纯 HTML→Markdown）。`web_search.py` 只保留兼容 facade，`scripts/check-web-search.py` 直接调用 `engines._min_score()` 等层内入口；新增调用应直接依赖具体层
- **`read_url` 内置工具**（取代已移除的 `read` skill）：本地抓取 + 转换优先，`use_proxy=true` 才依次尝试 defuddle.md / r.jina.ai；GitHub blob 自动改写 raw。失败返回 `{ok:false, error_code, message, attempts[], hint}`，成功返回 `{ok:true, markdown, tier, truncated, warnings?}`——错误必须让 agent 能区分「网络失败 / 登录壳 / 空页 / 不支持格式」。PDF（`unsupported_format`）显式拒绝；拒绝站点来自 `read.unsupportedHosts`（env `READ_UNSUPPORTED_HOSTS`，默认空）返回 `unsupported_site`，不静默返回二进制
- **`read_url` 的渲染兜底只由 `/api/read` 的 `render:true` 触发**，MCP 工具不暴露；命令经 `GATEWAY_RENDER_PROVIDER` 注入（`baseEnvironment` 与 `taskEnvironmentOverrides` 两处），渲染结果必须输出 HTML 并交给 `extract_article`，Swift 侧另做 HTML→Markdown 会导致两条转换路线漂移
- 渲染器非零退出时先解析 stdout 最后一行 JSON 的 `status`/`error` 映射为结构化错误码（`render_timeout`、`network_error`、`invalid_url`），无结构化结果才回退 stderr 末行并以 `renderer exit <code>: <detail>` 报告；`ok=false` 的退出 0 结果走同一错误映射
- **引擎挑战页与普通页面分开判定**：`http.get_text(detect_challenge=True)` 给搜索引擎用（命中 marker 即 `Blocked`）；页面读取传 `false`，否则 Wikipedia 的 `<noscript>Enable JavaScript</noscript>` 会让整篇文章被判成挑战页。登录壳由 `read_service._assess()` 在**转换后的 Markdown** 上判断
- Markdown 转换器不得跳过 `html/body/main/article` 这类结构容器：Wikipedia 的 `main-menu-disabled` 类名曾命中 boilerplate 正则，导致整页输出为空
- 百度广告位在解析层整块丢弃（标题链接含 `baidu.php`，或 `mu` 指向 `e.baidu.com` / `nourl.ubs` / `recommend_list`）；自然结果优先用 `mu` 真实地址，跳过 `baidu.com/link` 跳转解析。块内嵌广告不影响该自然结果保留
- 百度新版卡片的摘要位于 `<!--s-data:{...}-->` 注释的 `summaryData.generalLines[].data[].text`，`_baidu_summary` 优先解析它；`_text` 统一剔除 HTML 注释，避免 JSON 混入摘要。找不到容器时返回空摘要，不用整块文本兜底
- 搜狗摘要容器实际是 `div.space-txt`（旧正则只认 `p`，导致摘要全空）；`_text` 同时剔除 `script`/`style` 内容，避免 CSS 文本混入摘要
- 相关性改为「候选合并 + 打分排序」：各引擎解析结果全部进入候选池（仅过滤广告/空标题），按查询 token（ASCII 词 + 中文 bigram，无需分词/词表）的 IDF 加权覆盖率排序，分数低于 `retrieval.search.minScore`（可配置）丢弃，取 `retrieval.search.candidateTarget` 候选。**不再做 matched 二元过滤**——同义/词序/繁简等变体只影响排名，不会被直接删除。旧 `_matches` 的连续子串判据会让「网络NAT」因结果写成「网络地址转换（NAT）」而全灭
- 解析后过滤搜索引擎自身的搜索结果页（`_is_engine_page`：`sogou.com/sogou`、`baidu.com/s`、`so.com/s`、`bing.com/search` 等）；`baike.baidu.com` 等内容页与 `baidu.com/link?url=` 跳转链接不受影响
- `_scan_skills` 递归 os.walk：目录含 SKILL.md（Waza 式目录 skill）→ 跳过 `_SKILL_SKIP_DIRS` 子目录且只注册 SKILL.md 本身；无 SKILL.md 的普通目录 → 其内所有 .md（含附属子目录）照常注册
- `_find_skill_dir` 按 normalize 后注册名定位 skill 目录；扁平 .md skill 不在目录注册表，定位失败返回 None → `"skill not found"`（设计使然非 bug）
- **检索同义词表 = 仅用户配置**：`config.yaml` 的 `mcp.synonyms` 由宿主写入 `agent-gateway.yaml` 的 `server.mcp.synonyms`（env `MCP_SYNONYMS` 仅作覆盖）；`core/synonyms.py` 无内置词表，`load_synonyms()` 解析并缓存用户对象。词面检索臂调用 `split_expanded_terms()` 追加同义词，覆盖率与救援仍用原始 `split_terms()`，扩展不稀释原始命中。**该 env 由 `config.json` 声明并映射 `server.mcp.synonyms`**，脚本交叉断言两侧常量同值（`find_synonym_env_violations`）
- **工具参数默认值 = 内置默认 + 用户增量**（2026-10-10）：`tool_defaults.py` 的 `TOOL_ARG_DEFAULTS` 是内置，`config.yaml` 的 `mcp.toolDefaults` 是用户增量（**同名覆盖**，键结构 **tool name → args name → 值**）。宿主写入 `agent-gateway.yaml` 的 `server.mcp.toolDefaults`（env `MCP_TOOL_DEFAULTS` 仅作覆盖），Python `load_defaults()` 合并缓存。**该 env 由 `config.json` 声明并映射 `server.mcp.toolDefaults`**，脚本交叉断言两侧常量同值（`find_tool_defaults_env_violations`）。默认值直接决定每次调用的**返回量即 token 消耗**，故做成配置面；宿主默认模板不再重复内置值（单一来源为 `TOOL_ARG_DEFAULTS`），只在用户需要覆盖时写 `mcp.toolDefaults`
  - **schema 的 `default` 与 handler 兜底必须同源**：`DEFAULT_RECALL_LIMIT` / `LOOKUP_DEFAULT_LIMIT` / `IMPACT_DEFAULT_LIMIT` / `IMPACT_DEFAULT_DEPTH` 全部取自 `arg_default()`，两处各写一份字面量会漂移成「schema 声明 6、实际取 8」（recall 上次 10→8 踩过这个坑）
  - **项目图工具取代 `project_search`**：`project_lookup` / `project_impact` 接受 `project_id` 或已登记项目根 `path`，读租户状态目录下按 `sha256(realpath(project_root))[:16]` 派生的 `graph.sqlite`；`project_search` 的 MCP/REST 入口、retrieval arm 与底层实现已于 2026-11-02 全部移除
  - `project_lookup` 已接入通用检索层：`Pipeline("project_lookup")` 单臂 + 位次分 + `PassThroughGate`，详见 `project-graph.md`
  - **整数参数一律经 `_int_arg`**：客户端显式传 `null` 时 `arguments.get` 返回 None，直接切片 `all_found[:None]` 是**不截断**——静默把 token 治理关掉
- **检索调参集中在 `retrieval.*`（2026-12-18）**：`services/retrieval/tuning.py` 读取 `agent-gateway.yaml` 的 `retrieval.*`，覆盖管线限额、词面打分、召回扩展、关联扩散、吸引子与建边、搜索排序；每个信号有独立开关，缺省值保持基线。地板仍按嵌入模型自动标定并写入数据目录；禁止固化无评测来源的阈值
- **分数地板自动标定（2026-10-31）**：内置标定表已删除，所有模型都走自动标定。启动后台任务采样热/冷层各 100 条记忆，用自身开头 20 字当查询，取「命中自己」的语义分**中位数**作为地板，写入 `<数据目录>/retrieval_thresholds.json`。实测 jinazh768：hot 0.616（原人工表 0.62）、cold 0.569（原人工表 0.55），耗时 23 秒；同一批 25 条 known-item 上 hit@1 0.80、hit@5 0.96，与原手工覆盖值（hot 0.55）持平。取 5% 分位会低约 0.2（hot 0.321），放行大量无关记录。标定完成前用 `PROVISIONAL_FLOORS` 临时值，不阻塞调用；`POST /api/retrieval/calibrate` 可手动触发（`{"write": false}` 只试算）
  - 笔记层的 `notes_semantic` 按冷层地板 × 0.65 推导（两个模型的实测比值 0.64–0.71）；`notes_coverage` 是词项占比而非相似度，固定 0.50
- **检索分阶段下探**：`recall` 两层——`memory`（hot + cold 同层并行、按分数竞争）→ `notes`（`only_if_empty`）。`Stage` 只有 `name` / `arms` / `only_if_empty` 三个字段，**没有任何数字阈值**：数量下限就是调用方传入的 `limit`，质量下限是各臂自己的 `min_score`（`floors_for(tag)` 自动标定）
  - **hot/cold 不能拆成两层**：实测拆开后 hot 几乎总能凑满 limit（21 次查询里 hot 命中 21 次、cold 仅 1 次），而 cold 里躺着 0.764 的精确记忆，hot 用 0.56 的次要记忆把它挡住了。两者打同一个嵌入、分数同尺度，必须同层竞争
  - 教训：分层门槛曾设计成 `min_count` / `min_score` 常量，那是拿本机数据拟合出来的个人参数，换模型或换库就失效；能自动推断的只有两样——调用方的 `limit` 和自动标定的地板
- **关键词参数回归（2026-10-31 二次修订）**：`recall` 的 `keywords`（字符串数组，**必填**）成为主查询，`query` 改为**可选**的语义化描述；两者都传时双跑 + RRF 融合，只传 keywords 则单跑。推翻同日「关键词已移除」的结论，依据是新的 146 条真实样本对比：关键词 0.336 > 语义化描述 0.267 > 用户原话 0.199，双跑 RRF 0.377 高于关键词单跑 0.356
  - 两次结论冲突的原因：上一次把关键词当作「用户原话之外的第二次检索」，短标识符单独做向量查询召回极差；这一次关键词由模型从用户原话构造，本身就承担了改写职责
  - 未变的教训：schema 文案必须与实际行为一致（文案写 “each is searched separately” 会让模型过度传参）；`Stage` 若允许自带 `subqueries`/`fusion`/`scope`，就必须保证融合能读到过滤后的结果
- **交叉编码器重排（2026-11-09 起 recall 默认启用）**：`Pipeline(reranker=...)` 是可选钩子，`rerank.py` 的 `get_reranker()` 懒加载清单配置的重排模型（`RERANK_MODEL_DIR` 可覆盖，缺模型返回 `None` 即不重排，60 秒后重试，不阻断检索）。`recall` 启用，`RECALL_RERANK=0` 可关闭。100 条 known-item 隔离评测（生产 embedder jinazh768）：hit@1 0.90→0.97、mrr 0.932→0.975、返回条数 393→305、字符/查询 1621.5→1238.7、p95 458→2552 ms；首次 ONNX 加载约 600 ms，recall 的构建与运行统一放在 `asyncio.to_thread`
  - 重排后**丢弃非正分**：交叉编码器输出的是相关性 logit，负分即「不是这条查询的段落」，留着只烧 token
- **笔记向量缓存（2026-11-29 已下线）**：`project_notes` 整链移除，`note_vectors.sqlite` 不再读写；`recall` 的 `lexical_notes` 臂走 `NOTES_DIR`，独立于被删模块。`reranker`/`embedder` 仍由 `recall` 使用，常驻内存不因删除释放。
- **MCP 层文案统一英文，重复的收敛为常量**：这一层（工具返回、HTTP 端点、`logger.*`）面向**模型与开发者**，不与 `GATEWAY_LANG` 联动——面向终端用户的文案在 Swift 侧由 `L10n` 覆盖。盘点时发现 `'Hot layer not initialized'` 硬编码了 **6 处**，`set_memory_processed` 的 3 条参数校验在 MCP handler 与 HTTP 端点**各写一份**且是中文（与其余英文错误混着）——现收敛为 `ERR_*` 常量与 `err_bit_out_of_range()` 共用。判定口径：**重复出现的文案必须走常量**（单处出现的抽常量没有收益，重复的才有漂移风险；同一状态在两条入口提示不同，调用方无从归纳怎么改参数）
### 记忆生命周期（2026-10-23）

- `status` 是生命周期的唯一来源：`active` / `superseded` / `archived` / `deleted`，缺省视为 `active`；`disputed` 仍只表达事实矛盾，不复用为生命周期
- 覆盖必须「add 成功后再 update 旧条 metadata」，禁止先 delete；**禁止原地 update 记忆正文**（若将来必须原地更新，`processed` 置 0 且 `revision+1`，否则摘要流程会跳过演进后的内容）
- 图节点 metadata 由 `link.record_hot_memory` 的 `node_meta` 白名单**整块覆盖**：新增要持久化的节点字段必须同时进白名单（`level`/`importance`/`protected`/`tags`/`confidence` 已加），否则下一次写入即丢
- `processed`：bit0=已摘要、bit1=已作废；覆盖时只置 bit1 并保留 bit0，消费方用 `processed & (bit0|bit1)` 跳过
- 写入前对 active 热层做判重：≥0.97 幂等返回已有 id；0.90–0.97 正常落库并在返回里给出 `similar`
- `recall` / `catch_up` / `/api/memories/recent` 默认过滤非 active，`include_superseded` 才返回历史版本；`/api/memories/status` 是手工纠错入口
- 冷层摘要 payload 写 `source_memory_ids`；覆盖时对应点标 `stale`，检索默认过滤
- 超期清理：`superseded`/`deleted` 30 天，`active` 180 天
- 归档物理迁出（2026-12-21）：归档 pass 无条件把热层归档点复制到同存储的 `<hot>_archive` collection、校验 payload 后删除热层点；`GET /api/memories/archive` 返回 `hot_archived`/`archive_points`，`POST` 仅接受 `run`/`rollback`；`memory_get`、状态设置/恢复、supersede、processed 位与 purge 感知归档层，恢复 active 时带向量搬回热层并自愈双份残留；无配置文件键与开关

- 依赖清单唯一来源是 gateway 仓 `pyproject.toml` 的 extras（`proxy`/`memory`/`server`），不再有 `requirements.txt`

## 宿主侧接入补充（2026-11-03 从 AGENTS.md 迁入）

- 四个角色入口为 `services/edge/server.py`、`services/memory/worker.py`、`services/scheduler/worker.py`、`services/proxy/token_proxy.py`；旧单进程 `services/mcp/server.py`、`server_app.py`、`server_rest.py`、`server_rest_api.py` 与脚本 `scripts/server.py`、`scripts/minod.py` 已移除。工具处理器仍在 `server_memory.py`、`server_anchor_tools.py`、`server_recall_tools.py`、`server_memory_graph.py`，共享注册在 `server_tools.py`/`server_utils.py`，工具 schema 在 `server_tool_schema.py`，归档在 `services/memory/archive.py`，技能扫描在 `server_skills.py`。`hot_memory`/`qdrant` 运行态一律经 `core/runtime_state.py` 存取
- 锚点摘要刷新运行时由 `memory-worker` 按租户创建与显式停止，ASGI 请求与后台调度任务经 contextvar 绑定；停止后清空 queued/inflight，写入钩子无运行时 no-op
- `token_proxy.handle_proxy` 只做编排：`_prepare_request` → `_apply_rewrites` → `_forward`，共享字段放在 `_ProxyState`
- 常驻进程生命周期由 `PythonDaemon`/`GatewayProcessSupervisor` 守护（启动/崩溃重启/健康检查/停止），`MCPProcessManager`/`TokenProxyManager` 负责业务决策（State 语义、EventBus 广播、复用探测、通知）
- 配置统一经 gateway `core.config`（显式 env → `agent-gateway.yaml` → 默认值）读取；宿主注入角色与租户运行环境（见 `contracts/env.json` 与 `runtime.json`），不再注入 `QDRANT_PATH`、`MCP_SYNONYMS`、`MCP_TOOL_DEFAULTS` 等配置面 env；`contracts/memory.json` 定义快照、embedder 目录、共享 Qdrant 命名空间与 `/api/memory/schedules` 字段
- 端口仅通过 `MCP_PORT` 环境变量传递（config mcp.port → env）
- `MEMORY_SERVER_URL` 从配置 mcp.port 动态计算，确保总结流水线连对端口

## 摘要流水线（Python 侧）

- summarize 经 `GatewayEntry.summarize` 模块入口，作为内部任务注册到 TaskScheduler，由 `PythonScriptRunner.shellCommand(entry:)` 生成 `.sh` 命令执行，所有 env 通过内联命令传入
- summarize.py 防重复触发：单实例文件锁 + 距上次完整总结 < 6h 跳过；mcp-summary 注册时 enabled 直接 register（不先 unregister，避免清 last_fire 后 handleMissed 每天重复补触发）
- summarize.py 输入侧质量门（方案 E v5，细节见 notes 分类文章/工具使用/总结流水线审计与质量门方案.md §五）：规则层零 LLM 过滤低质记忆（截断占位/半词/过短等）+ LLM 3 票复核（3 全 drop 才 drop + fail-open），丢弃不标记 processed 保留下轮重评估
- summarize.py 输出侧主题归属过滤（2026-08-18，根治「正文偶然命中导致错位归并」）：`_file_topic_feature`（文件主题特征=相对路径+所有 H1 标题+首段）+ `_hit_topic_relevant`（组关键词 ≥1 命中主题特征才算相关，正文命中不算）→ `_decide_merge` 前过滤 hits，无主题相关候选判定新建；fallback_merge 用过滤后 hits；检索加权 `title_matched`（路径+首段命中优先）+ `_gen_new` 复用目录优先 + `_sanitize_new_dir` 共享主题词回退
- summarize.py 输出侧 merge 去重三层防线（2026-08-07 修复，真实跑 11 处重复段根因）：
  1. **上下文**：`SUMMARY_MERGE_LOOKBACK_CHARS=8000` + `_relevant_segments`（按 facts 与段体 difflib ratio 排序取 top 段，兜底文件头）——防大文件前 2K 截断看不到文件尾既有段，LLM 无从判断重复
  2. **机械兜底**：`_max_segment_similarity` 多级标题 `#{1,6}` 切段 + **覆盖率指标**（SequenceMatcher matched/len(new_content)），`SUMMARY_DUP_SIM_THRESHOLD=0.7` 超值判无增量跳过（0.8 ratio→0.7 覆盖率，实测 ScanTextUtil 重复 0.767）
  3. **LLM 语义判定**：`_gen_merge` prompt 第 8 条 no_increment——改写式重复（措辞不同但信息已被既有段覆盖）拦截
  - 契约：`_gen_merge` 正常返回 `{title,content,supersedes}` **不带 action**，仅 no_increment 带 `{"action":"no_increment","reason":...}`——防 `results.append({..., **item})` 中 action 覆盖局部变量污染 fallback_merge
  - 纯 ratio 阈值不可分：真重复与正常段区间重叠 → 覆盖率 + LLM 语义双判定
