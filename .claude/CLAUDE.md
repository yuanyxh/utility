# Utility 项目

**必须基于事实而不是猜测**

## 项目概述
macOS 菜单栏工具，Swift + AppKit + SPM。
- 默认 regular 应用（Dock 图标 + 主菜单），终端窗口为主窗口；`app.hideDockIcon: true` 切回纯菜单栏
- NSStatusItem 菜单栏入口
- NSPanel floating 面板：剪贴板管理、翻译、Stage 暂存
- Carbon EventHotKey 全局快捷键
- GRDB 本地 SQLite 存储
- Vision OCR 屏幕区域识别

## Git 流程
- 用户测试通过后才 commit
- 只提交暂存区（`git commit` 不加 `-a`）
- 提交前检查 `default-config.yaml`、`README.md`、`AGENTS.md` 是否需要同步更新
- 如需更新，改后等用户确认，不继续提交动作

## Build
- Clean build: `rm -rf .build && swift build`
- 二进制路径：`.build/debug/utility`、release 为 `.build/release/utility`（SwiftPM 维护的符号链接）
- 实际产物目录随 SwiftPM 版本变化（旧 `.build/arm64-apple-macosx/{debug,release}`，新 `.build/out/Products/{Debug,Release}`）——**脚本中禁止硬编码，用 `swift build -c <config> --show-bin-path` 查询**
- 验证改动进二进制：`strings .build/debug/utility | grep keyword`
- ⚠️ `package-utility.sh` 曾硬编码 `.build/arm64-apple-macosx/release/utility_utility.bundle` 且包在 `if [ -d ]` 里，新版布局下该目录不存在 → 资源 bundle 被**静默漏拷**（app 18M→9.8M），启动即 `Fatal error: unable to find bundle named utility_utility`（`resource_bundle_accessor.swift`）。资源缺失一律硬失败，不做条件跳过

## 核心架构

- 目录分层：`Sources/Core` 仅 Foundation 与共享契约（`scripts/check-architecture.py` 禁止 UI 框架）；平台适配与 UI 契约（`PanelProtocol`/`AppWindowRegistry`/`WindowPositioning`/`PasteHelper`/`SelectedTextService`/`HotkeyManager`）在 `Sources/Platform`，UI 与装配在 `Sources/App`
- `workspaces.json` 由 `WorkspaceStore` 用 `flock` 串行：App `save` 合并磁盘最新 `protocolConfig`（磁盘损坏先隔离再抛错，不覆盖），CLI 只走 `updateProtocol` 改 `protocol`，`WorkspaceManager` 轮询也经 `store.load()`
- gateway 持久化文件清单以 `contracts/data.json` 为契约（含 `mesh/`、`summarize_last_run`、`runtime/*.json`、`snapshots/memory` 的归档标记）；宿主 `scripts/check-data-contract.py` 校验 `ArchiveScope` 双向一致
- gateway 契约固定 17 个并写入 manifest：`env, entries, graph, data, prompts, conventions, config, api, tools, graph-protocol, runtime, memory, proxy, quality, summarize, mesh, observability`；Swift 常量由 `scripts/gen-contracts.py` 的 7 个生成器产出，`scripts/check-contracts.py` 统一校验 17 项（含 `observability.json` 的渠道/事件/隐私策略、旧 logging 字段派生、摘要错误码与 Swift `LLMCallLogEvent`/`LLMFailureKind` 一致性），禁止手写契约副本；消费与同步规则见 `.claude/docs/architecture/contracts.md`
- `EventBus` 使用 `EventKey<Payload>` 类型化键（`AppEvent`/`PanelEvent`），禁止字符串键与 `Any?` 载荷；handler 在发布线程同步执行

**修改某个模块前，先读对应的架构文档**（逐字保留实现细节、踩坑过程与验证数据）：

| 模块 | 文档 |
|---|---|
| Python 层位置 / 模块入口 / wheel 安装 / prompts 定位 | `.claude/docs/architecture/python-layout.md` |
| 面板 / EventBus / 热键 / Stage / OCR / 内存诊断 | `.claude/docs/architecture/panel-ui.md` |
| PythonScriptRunner / PythonDaemon / 日志 | `.claude/docs/architecture/python-runtime.md` |
| Token Proxy | `.claude/docs/architecture/token-proxy.md` |
| llm_client / 提示词 / MCP 描述文案 | `.claude/docs/architecture/llm-and-prompts.md` |
| MCP 服务 server.py | `.claude/docs/architecture/mcp-server.md` |
| Agent Mesh / 服务卡 / 工作区协议 | `.claude/docs/architecture/agent-mesh.md` |
| 项目依赖图 graph.sqlite / graphIndexer | `.claude/docs/architecture/project-graph.md` |
| 组件总览 / 并发 / 内存基线 | `.claude/docs/architecture/overview.md` |
| 多终端 tmux / SwiftTerm | `.claude/docs/architecture/terminal.md` |
| 终端工作区 / 布局 / 会话恢复 | `.claude/docs/architecture/workspace.md` |
| 配置加载 Yams / 键名解码 | `.claude/docs/architecture/config.md` |
| 跨仓契约 / 协议消费与同步 | `.claude/docs/architecture/contracts.md` |
| 换机迁移 / 数据归档 / 首启引导 | `.claude/docs/architecture/portability.md` |
| 构建、验证与 scripts 目录 | `.claude/docs/architecture/build.md` |
| RSS 采集 / 解析 / 日报 | `.claude/docs/architecture/rss.md` |
| 检索性能约定 | `.claude/docs/architecture/retrieval.md` |
| 记忆神经网 v3 / 质心与嵌入模型 / 建边与重放 | `.claude/docs/architecture/memory-brain.md` |

以下只列**每次改动都必须遵守的不变量**；原因与历史案例在文档里。

### 面板与 UI
- 面板零引用 PanelManager，只经 EventBus 发 requestShow/Close；PanelManager 是唯一 show/close 入口，栈顶优先，Stage 不入栈
- `didResignKey` 用 `DispatchQueue.main.async` 等通知链完再读 `NSApp.keyWindow`，不用 didResignActive
- 定向粘贴不能直接 `sendAction(paste:, to: firstResponder)`：非文本 firstResponder 会抛 unrecognized selector 导致 SIGABRT；用 `tryToPerform` 沿响应链，兜底 `sendAction(to: nil)`
- 跨模块通信走 EventBus，禁止直接持有对方引用
- `HotkeyManager.keyCodeMap` 必须完整覆盖 26 个字母 + 常用符号；`parse` 的 keyCode 用 Optional，**不能用 0 表示未匹配**（`a` 的 ANSI 键码就是 0）
- 热键只在启动时 `registerAllHotkeys()` 注册，配置重载不重注册 —— 改热键要重启 app
- Stage 拖放检测用 mouseDown/mouseUp 的 changeCount 快照对比，不能只看 hasContent（`.drag` 残留会误判）
- 请求封装类必须用 `RequestConfig` struct 收束全部控制参数，不拆成单独函数参数
- i18n 唯一数据源是 `Sources/Resources/<lang>.json`；Swift 访问器由 `scripts/gen-l10n.py` 生成到 `L10nKeys.swift`（禁止手改）；占位符只用 `{name}` / `{name:d}` / `{name:.Nf}`（禁止 `%@`/`%ld`/`String(format:)`）；改 JSON 后必须重新生成，打包前跑 `gen-l10n.py --check` 与 `check-l10n-contract.py`；运行时切语言用 `refreshAllTitles()` 模式
- Python 侧语言包由 agent-gateway 自持（`src/agent_gateway/locales/*.json`），本仓不生成、不校验
- MCP 服务必须 `json_response=False`（SSE）；JSON 单响应没有 sink，会静默丢弃 `notifications/progress`，详见 `mcp-server.md`

### 配置与设置
- 新增或修改配置键必须在同一次改动中同步：`default-config.yaml` → `ConfigTypes` 模型与解码 → `SettingsCatalog` + `Sources/App/Settings/` 表单与 i18n → `README.md`/`README.zh.md` 配置表 → `AGENTS.md`、`.claude/CLAUDE.md`、`.claude/docs/architecture/config.md` 契约；漏同步会触发 `SettingsModelTests` 与 `settings-check --coverage` 失败，详见 `.claude/rules/config-settings-sync.md`
- 验证配置改动必须跑 `bash scripts/run-tests.sh` 与 `bash scripts/e2e-settings.sh`（临时 `HOME` + `CFFIXED_USER_HOME`，不触碰生产配置）

### 类型化边界
- 跨语言 JSON/YAML 未知键树与配置读写统一走 `ConfigValue`（`Sources/Core/ConfigValue.swift`），快照/归档/网络/SSE/CLI payload 使用 `Codable` DTO 或 `ConfigValue`；生产与测试同口径禁止新增 `[String: Any]`、`as? [String: Any]` 与 `JSONSerialization`
- 动态访问门禁 `python3 scripts/check-dynamic-access.py` 扫描 `Sources/**/*.swift` 与 `Tests/**/*.swift`，白名单 `scripts/dynamic-access-allowlist.txt` 只减不增（生成契约文件豁免），已接入 `scripts/run-tests.sh`；细节见 `.claude/docs/architecture/config.md`

### 符号提取（Scanner）
- 旧的 `.utility/deps.sqlite` 扫描链已于 2026-11-02 移除，**禁止重新引入**；项目索引只有 `graph.sqlite`，见 `project-graph.md`

### Python 运行时
- **新增跨语言 env 必须同时加两个注入点**：`baseEnvironment()` 与 `taskEnvironmentOverrides()`（`.sh` 任务），漏一个会「服务里生效、定时任务静默回退默认」；配置面键由 gateway `core.config` 按 env → `agent-gateway.yaml` → 默认值解析，宿主不再注入 `config-surface` env
- 端口解析必须缓存；显式配置 `port > 0` 始终优先、不走缓存
- `terminationHandler` 的身份判断 `process !== p` 必须放在 `isStopping` 之前；崩溃判据包含非零退出码
- 健康检查必须 `async/await` + `@MainActor`，禁止 `DispatchSemaphore`（阻塞主线程导致回调死锁）
- 崩溃重启前先探测端口，健康则认领而不是再 spawn
- 应用退出必须走 `stopAndWait()`（并发等子进程死亡，整体 6s 上限）；异步 `stop()` 之后进程立即退出会把子进程过继给 launchd——它连 SIGTERM 都不响应，会继续占端口与 Qdrant 存储
- 跨语言契约由 gateway 仓导出 `contracts/*.json`；本仓不再扫 Python 源码，`Sources/Gateway/` 是打包同步副本，`scripts/check-contracts.py` 与 `scripts/gen-contracts.py --check` 在打包与 run-tests 都跑
- 进程按**模块名**启动（`GatewayEntry`），宿主侧不得出现 `.py` 路径；资源定位只经 `GatewayResources`
- `GatewayEntry` 必须与 gateway 的 `contracts/entries.json` 一致（`scripts/check-gateway-entries.py` 薄入口，打包与 run-tests 都跑）
- 首启装 wheel：每步都要有超时；**extras 必须 import 通过才写戳**（pip 对未知 extra 只警告、退出码仍 0）；失败写 `.agent-gateway-broken` 标记，`isGatewayAvailable` 据此不注册定时任务
- 开发态默认用同级仓源码（`PYTHONPATH`），`UTILITY_GATEWAY_USE_WHEEL=1` 才切到 venv 里的 wheel ——**打包产物只能靠这个开关在本地验证**

### Token Proxy
- 转发上游**不得透传客户端 `Accept-Encoding`**：`skip_headers` 排除 + `headers["Accept-Encoding"]` 显式声明，两处都要
- 规则注入必须注入**每一条**真实用户消息，不能只注入最后一条（注入点移动会让 prompt cache 前缀每次断）
- 含 tool_result 的消息必须插到**最后一个 tool_result 之后**，禁止 `insert(0)`
- 响应注记会被模型复述，请求侧必须剥离 assistant 消息里的注记行
- 响应注记不得追加到**结构化回复**：最终文本是单个 JSON 对象时跳过（`/goal` evaluator 严格解析，尾部多一行即报 `JSON validation failed`）
- **分类器请求必须跳过全部内容改写并改路由到配置的分类器模型**：`proxy_request_profiles` 的 `claude-classifier` profile（客户端白名单 + 非流式 + 无 tools + messages≤2）令 `skip_rewrites=true` 并按 `modelProxy.classifierModel`（env `MODEL_PROXY_CLASSIFIER_MODEL`，无宿主默认；设置界面在启用代理时要求必填，空值不覆盖）改写 model，跳过规则注入、tool_output_dedup、output_filter、note_strip 与响应注记；SSE 与 JSON 路径都跳过，协议转换与记录保留；新请求类型只加 profile，不在核心阶段写分支；Claude 专属实现集中在 gateway `proxy_claude_classifier.py`，分类器请求 `max_tokens<256` 提升到 256，非流式 200 响应由响应守卫把唯一明确 `<severity>N</severity>` 归一化为严格 verdict（不可修原样透传保持 fail-closed）；纯文本/XML verdict 被改写污染会触发 automode-parsing-error
- 协议判据优先取入口路径，路径不表明协议时才回退请求体启发式
- `finish_reason → stop_reason` 映射是单一常量 `FINISH_REASON_MAP`，转换层兜底、记录层保留原样；反向映射用 `STOP_REASON_MAP_REVERSE`
- **上游端点路径必须按 provider 协议映射**（`PROVIDER_PATH_MAP` / `_provider_path`），不能直接拿客户端入口路径拼 URL——否则转换后的 body 打到对方协议不存在的端点上，上游 404；anthropic provider 缺 `anthropic-version` 时补默认值
- 转发入口 `/v1/*`、`/open/*`、`/raw/*` 共用同一 handler，路径在 `_upstream_path` 归一；`/raw` 是透明入口，跳过全部内容改写（规则注入/去重/瘦身/注记），其余能力照常

### LLM 调用与提示词
- Python 侧唯一 LLM 出口是 `llm_client.py`；配置唯一消费入口是 `core.config`，取值顺序 **显式 env → `agent-gateway.yaml` → 调用方 default**，不得在别处直接读配置或另设默认。这些模块现在都在 agent-gateway 仓，改动在那里验证
- LLM 传输稳定性跨 Swift/Python 对齐：传输/HTTP 失败分类同名（Swift 直连不做 empty/truncated/no_choices/no_content 严格内容校验）；瞬时故障（四类 timeout、connection/protocol、429/5xx）才可重试，总尝试 ≤2 且仅后台开启，默认单次且禁止与调用方重试环叠加；400/401/402/403 不重试；超时走 `llm.timeout` / `ConfigDefaults.defaultAITimeout`；失败日志为结构化 JSON（`llm_client.log`、`debug.log` `[llm]`）
- 系统提示词不再以 `role=system` 发送：通过 `compose_user_prompt` / Swift `PromptManager.composeUserPrompt` 折叠为单条 user 消息（`---system_prompts` 包裹系统提示词、`---content` 包裹正文，系统提示词为空时保持纯正文）
- `LLMTarget.ready` 与 `configured` 别混；**api_key 为空是合法的**（表示透传客户端 key）
- 提示词在 gateway 仓的 `prompts/<lang>/<feature>.md`，打包时拷到 `Sources/Gateway/prompts/`；目录优先级：用户覆盖（`~/.config/utility/prompts/`，语言无关）→ 内置（当前语言 → `zh-Hans` 基线）
- 提示词清单由 gateway 导出 `contracts/prompts.json`，每个提示词 front-matter 必须声明 `group`（`translation`/`rss`/`memory_summary`/`memory_brain`/`memory_anchor`/`quality`）；新增/删除提示词须同步运行 `scripts/check-prompts-contract.py` 与设置页分组文案
- 设置页「提示词模板」可编辑全部 25 个提示词，覆盖唯一落盘 `~/.config/utility/prompts/<feature>.md`（恢复默认移入废纸篓）；旧 `translation.prompt` / `prompts.templates` 启动时迁移后移除，不得重新引入内联模板配置键
- gateway 侧提示词保存后由宿主调用 `POST /api/prompts/reload` 清 `prompt_loader` 进程内缓存；Swift 侧下次调用即生效
- 渲染**禁用** `str.format` / 逐 key 替换，必须按名字**一次性**替换
- 语言唯一判据 `L10n.resolvedLanguage()` / `GATEWAY_LANG`
- 工具描述与参数描述固定英文，不进语言目录；参数描述只做 `inputSchema.description`，未登记的键抛 `MissingParamText`
- `param.memory_content` 与 `TOOL_DESCRIPTIONS["remember"]` 必须同为三要素口径
- `context` 只写情境/背景（触发问题、何时何地适用、关联项），**禁止**验证状态、待办与「为什么保留」类备注；`param.memory_context` 与 remember 描述必须同口径
- 翻译请求必须 `thinking: enabled` + `reasoningEffort: low`；关闭思考会让模型在 auto 模式对短词/中英混合句原样返回。`target=auto` 输出为空或与可翻译输入相同时用固定方向重试一次（`TranslationRetryPolicy`），代码/URL/数字/缩写不重试

### MCP 服务（server.py）
- 记忆覆盖必须「先 add 成功后软标记旧条」，禁止先 delete；禁止原地更新正文；消费方用 `processed & (bit0|bit1)` 跳过已沉淀/已作废条目
- 图节点 metadata 由 `link.record_hot_memory` 的 `node_meta` 白名单**整块覆盖**：新增要持久化的节点字段必须同时进白名单（`level`/`importance`/`protected`/`tags`/`confidence` 已加），否则下一次写入即丢
- 摘要折叠：`_write_memory` 去重命中时返回既有节点 id，折叠方必须把它排除出归档名单；层级上限 3，达顶的节点不再折叠但仍占预算名额
- 归档条目物理迁出：归档 pass 无条件把归档点复制到同存储 `<hot>_archive` collection、校验 payload 后删除热层点；`GET/POST /api/memories/archive` 仅支持 `run`/`rollback`，无开关与配置键；`memory_get`、状态设置/恢复、supersede、processed 位与 purge 感知归档层，恢复 active 带向量搬回热层
- 记忆快照：Qdrant 热/归档/冷层随迁移导出到 `data/snapshots/memory`（schema `agent-gateway/memory-snapshot/v1`，manifest 必需字段来自 `memory.json`）；导入先由 `MemorySnapshotValidator` 校验 complete、embedder model/tag/dims/identity、集合点数与分片，再经 gateway `memorySnapshot` CLI 或 `/api/memory/snapshot/{export,restore}` 恢复；任何缺快照、不完整、维度或点数不符都必须拒绝并映射为本地化错误
- 调度状态：`TaskStatusSnapshot` 字段与 `memory.json` 的 `schedule.task_fields` 一致，任务状态值来自 `ProtocolConventions.DomainStatus.ScheduleRunStatus`；gateway `/api/memory/schedules` 为只读状态入口
- 冷层集合维度不一致：`logger.error` + **禁用冷层**，不拒绝启动
- 同义词只来自用户配置 `server.mcp.synonyms`（`MCP_SYNONYMS` 仅作 env 覆盖，无内置表），在查询词扩展时并入 `split_terms`；工具默认值 = 内置默认 + 用户增量；配置键与 env 映射以 `config.json` 为准
- schema 的 `default` 与 handler 兜底必须同源（`arg_default()`）
- 整数参数一律经 `_int_arg`（显式传 `null` 会让切片变成不截断）
- MCP 层文案统一英文，重复文案必须走常量
- `websearch_engine` 内置在 `server.py`，分三层：`search/engines.py`（引擎搜索）→ `fetch/http.py`（抓取）→ `markdown/html.py`（HTML→Markdown）；`web_search.py` 只是兼容 facade
- `read_url` 内置，已取代 `read` skill：本地优先，`use_proxy=true` 才走 defuddle/jina；失败必须返回 `ok:false` + `error_code` + `attempts`，禁止把登录壳或空内容当成功
- 页面读取不要把 `Enable JavaScript` 等字样当挑战页（只有搜索引擎请求启用 `detect_challenge`）；结构容器 `html/body/main/article` 不得被 boilerplate 规则跳过
- `read_url` 的渲染兜底只由 `/api/read` 的 `render:true` 触发，MCP 工具不暴露；命令经 `GATEWAY_RENDER_PROVIDER` 注入（`baseEnvironment` 与 `taskEnvironmentOverrides` 两处），渲染结果必须输出 HTML 并交给 `extract_article`，Swift 侧另做 HTML→Markdown 会导致两条转换路线漂移

### Agent Mesh
- 服务卡 `ready` 必须由主会话前台进程名匹配 `start_command` 首个 token 派生（`MeshAgentState`）；空 shell 是 `offline`，未配置启动命令的工作区始终 offline
- `kind=task` / `reply` 注入主会话为单行提示词；task 附 `reply_to` 回执指令，reply 不附（防回执乒乓）
- 向 agent TUI 注入命令必须分两步：先发文本，再补两次 `Enter`（TUI 会把批内换行当粘贴内容）

### 记忆神经网（memory brain）
- `neurons.centroid` 必须与 `EMBEDDER_MODEL` 同源同维；换模型先跑 `memory_centroids.py`（VACUUM INTO 备份）再 `--sparse --force`，否则图按维度分裂
- 建边写入权重用原始余弦、门槛由 gateway `retrieval.network.minSynapseWeight` 配置；高置信自动接受只是全量回填的临时策略，已回滚，禁止恢复为默认
- 桥接边 `kind='bridge'` 绕过门槛、归档后可复活；`llm_skipped` 时必须告警
- 提示词副本必须与 gateway 源仓一致；facts 按 evidence 幂等，同一证据不重复计 support
- 分组继承 = 近邻多数投票，阈值由 gateway 配置/标定；日任务 24h 增量、周任务全量回扫；重放种子只取有活跃突触的神经元，`neurons.importance` 由成员聚合
- naive 时间戳代表本地时间，读取统一经 `forgetting.as_utc` 转 UTC；新写入必须带时区，禁止把 naive 当 UTC
- 冷层摘要 `importance` 取源记忆最高值（无源回退 5），禁止固定写 5 让重要事实降级
- 记忆锚点：v9 schema 在 v8 基础上新增 `fact_embeddings(edge_id, model, dims, text_hash, vector, updated_at)` 持久化强锚点事实嵌入（按 `EMBEDDER_MODEL` 身份/维度与文本哈希失效重算，启动 pre-v9 备份），v8 在 v7 基础上给 `anchors.role`、`entity_aliases.role/source` 加列（启动 pre-v8 备份），v7 给 `memory_edges(type='fact')` 加 `anchor_worthy`/`anchor_reason`/`functional` 与部分索引（启动 pre-v7 备份）；单一隐式自我锚点对任意语种、任意国家用户成立：规范名 `self`、`role='self'`，任意语言第一人称自指必须经跨语种抽取契约归一到同一实体（`aliases` 保留原文表面形式并标 `role='self_ref'`），禁止用中英文代词词表硬编码，历史分裂锚点与身份别名由 `agent-gateway/scripts/migrate_memory_self.py` 迁移归并；精确别名优先于向量模糊匹配，模糊必须同 `EMBEDDER_MODEL` 同维且余弦 ≥ `recall.fuzzyFloor`（按模型标定）；事实抽取与矛盾判定只用原始 content，禁止把检索用 Context 送进抽取；单值 slot 按 `functional` 判定关闭同槽旧边、多值并存；实体归并高置信自动、低置信记候选并写审计；锚点强相关按事实是否属于主体稳定个人画像属性判定：来源须直接以主体为陈述对象而非仅作附带例子，脱离当前会话仍成立且对未来无关会话有画像价值；维度开放、无白名单，来源体裁不决定真假，指令/规则与系统元数据不是画像；独立 `anchor_validate` 复核 `subject_bound`/`session_independent`/`source_direct`/`source_about_subject`/`personal_attribute`/`stable_general`/`profile_value` 全部通过且理由非空；来源缺失、校验不可用/异常/未得出结论保留 `anchor_worthy=NULL`（仍 fail-closed，不进画像/recall），由自动重判重试，只有明确判否才写 0；画像与 recall 只展示 `anchor_worthy=1` 且有证据事实（negative 偏好可保留），按 `profile_sort_key` 排序，recall 自我锚点只认 `role='self_ref'` 自指别名，条数上限 `recall.maxFacts` 经 `MEMORY_ANCHORS_RECALL_MAX_FACTS` 覆盖且不暴露为本仓配置键；锚点相关性完全本地、不调用 LLM：按 `profile_sort_key` 生成字面重合与画像先验分，读取持久化 fact 嵌入（v9 `fact_embeddings`，缺失/哈希变化时按当前 `EMBEDDER_MODEL` 懒回填）做余弦粗筛（核心槽位 `residence`/`spouse` 最多 3 条直带），前 20 条经本地 CrossEncoder `bge-reranker-base-int8` 重排并保留正分至多 `maxFacts` 条，reranker 不可用/异常时降级本地字面/画像/向量融合排序；`recall` 返回 `anchors_relevance`（engine/degraded/每锚点计数与每候选各阶段分数/latency_ms），日志 `[anchors] relevance` 摘要不含查询与事实正文；`anchor_worthy` 未判定由 gateway `services/memory/anchor_rejudge.py` 在 `consolidation_scheduler` 小时 tick 自动有界重判（每轮最多 80 条、批 ≤40、并发 ≤2、单次调用超时走 `llm.timeout` 且后台重试总尝试 ≤2；失败保持 NULL 并指数退避，新边优先；无新增配置键），`agent-gateway/scripts/backfill_memory_facts.py --rejudge-anchors` 与自动任务共用实现并保留手动游标/备份，未回填只计入 `unjudged_count`；v10 schema 新增 `anchor_summaries` 缓存锚点画像摘要（agent-gateway `services/memory/anchor_summary_{store,generate,refresh}.py`，独立 `memory_anchor` 提示词组，delta 事实增量重算、失效要点本地清理、失败退避；`AnchorSummaryRefreshRuntime` 由 `serve` 创建并显式启停、contextvar 绑定、daemon 执行、按 `(db_path, anchor_id, lang)` 去重，退避/未配置访问过滤计入 `queue.skipped`），`anchor_get` 返回最多三跳仅经 active 锚点的 `related_profiles`（`via_path` 可追溯、有界截断）、缓存 `summary` 与异步 `refresh`，`anchor_list` 带摘要预览与状态，只读状态 `GET /api/memory/anchor-summaries`、日志 `[anchor_summary] refresh`、回填 `scripts/backfill_anchor_summaries.py`；摘要不注入 recall
- recall 词面兜底与别名匹配在 gateway 仓：`LexicalMemoryArm` 全量扫描活跃 `memory_nodes`（IDF 加权原始关键词 + CJK bigram，分数封顶由 gateway 配置），reranker 判负的词面命中按 `rerank_rescued` 保留（状态 `weak_match`）；`SemanticArm` 同时查 `entity_aliases`，命中仍经 `entity_hit` 边界校验

## 设计原则

### 最小暴露
- 类的内部实现用 private/fileprivate，仅对外暴露必要的 public/internal API
- 不在 AppDelegate 暴露内部属性供外部调用——自管生命周期

### 解耦
- 视图与逻辑分离：Service/Manager 不依赖 NSView/NSWindow/NSViewController
- PasteHelper、SelectedTextService、Translator、OCRService 全部无视图依赖

### 单⼀调用
- 核心逻辑不依赖 UI 上下文，可直接从 CLI 或无头模式调用

### 拒绝猜测
- 看不懂某段代码为什么那样写时，先查 git log 看提交记录和 commit message
- git 记录看不出来时问用户，不要自己假设
- Bug 修复依赖现实调试信息，禁止靠猜测修改

## Agent 基座
- 状态：`.agent/status.md`（每次任务开始读一次，只读目标与阻塞）
- 决策与教训：`.agent/decisions.md`、`.agent/lessons.md`
- 环境与驱动方式：`.agent/environment.md`（含可脚本化入口与已知缺口）
- 领域：`.agent/domains/macos-desktop-app.md`、`.agent/domains/terminal-integration.md`
- 规则（权威正文在 `.agent/rules/`）：技能规则 `{testing,engineering,design,vcs,ui,observability,documentation,documentation-audience,generalization,protocolization,collaboration}.md`；路径规则 `.claude/rules/*.md` 只保留 `paths` 并指向 `.agent/rules/`
- 技能：权威正文 `.agent/skills/{build,hunt,review,learn,upgrade,steward,sandbox}/SKILL.md`；平台入口 `.claude/skills/*/SKILL.md` 只做指针
- 知识索引：`.agent/knowledge/README.md`
- 体检与隔离：`.agent/agent-health.md`、`.agent/sandbox.md`；钩子 `.claude/hooks/agent-maintenance.sh`（SessionStart）

## 维护约束
- 改动须通过 `python3 scripts/check-overfitting.py`；过拟合定义与程序化检查见 `.claude/rules/overfitting.md`
- 真实私人信息禁止写入仓库跟踪文件、文档与提交记录，只使用合成占位；见 `.claude/rules/privacy.md`
- 修复、发布、重构或用户纠正后运行 `learn`，无新事实不记录
- 体检报告过期或增删 agent 资产前运行 `steward`，不触碰业务代码
- 集成与端到端验证前用 `sandbox` 建一次性环境，禁用生产凭据与数据
- 记忆、规则与用户当次修正冲突时停止确认，旧条目标记 superseded
- 证据分级（TST-07）：L1 存在性（构建/符号/路径可达）、L2 行为（脚本或日志断言）、L3 端到端（真实交互/截图）。汇报必须标注级别，未达 L3 时列出待验项
- 架构与逻辑升级一次到位：不考虑降级、不保留旧架构旧逻辑、不做兼容回退、不加开关或配置项，直接升级到新架构并移除旧实现

## 未来规划
- **仓边界（2026-10-26 定）**：Python 能力层迁往独立仓 `agent-gateway`（随 app 分发 wheel，首启装 venv）；
  服务端与 RN/Expo 在独立 workspace 仓（Node/TS）。**禁止在本仓新增服务端、Agent、移动端代码**，
  也禁止把 Python 层再做成本仓内的"多包"；`Sources/MCPScripts` 已于 2026-10-26 随 G2 删除
- Orchestrate 已实现 + 真实测试验证通过（2026-07-15），但代码已移除（2026-08-03 确认），设计沉淀见 `.agent/plans/legacy/agent-orchestrate.md` 与 `.agent/plans/legacy/design-notes.md`
- devflow 研发编排（云效需求拉取 → 子会话 → 状态流转 → 汇报）为当前落地方向
- MCP 移植、Agent 寄生模式已完成；项目依赖图持续维护
