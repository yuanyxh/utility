# Utility 项目

**必须基于事实而不是猜测**

## 项目概述
macOS 菜单栏工具（Swift + AppKit + SPM）：终端主窗口、NSStatusItem、floating NSPanel（剪贴板/翻译/Stage）、全局热键、GRDB 存储、Vision OCR；功能清单见 `.claude/docs/architecture/overview.md`。

## Git 流程
- 用户测试通过后才 commit；只提交暂存区（`git commit` 不加 `-a`）
- 提交前检查 `default-config.yaml`、`README.md`、`AGENTS.md` 是否需要同步更新
- 如需更新，改后等用户确认，不继续提交动作

## Build
- Clean build：`rm -rf .build && swift build`；产物目录用 `swift build -c <config> --show-bin-path` 查询，**脚本禁止硬编码**；资源 bundle 缺失一律硬失败，见 `.claude/docs/architecture/build.md`
- 验证改动进二进制：`strings .build/debug/utility | grep keyword`

## 核心架构
- 目录分层：`Sources/Core` 仅 Foundation 与共享契约（`scripts/check-architecture.py` 禁 UI 框架）；平台适配与 UI 契约在 `Sources/Platform`，UI 与装配在 `Sources/App`
- 跨模块通信走 EventBus：`EventKey<Payload>` 类型化键（`AppEvent`/`PanelEvent`），禁止字符串键与 `Any?` 载荷；handler 在发布线程同步执行
- 数据与协议契约见 `.claude/docs/architecture/contracts.md`：
  - gateway 契约固定 17 个并写入 manifest；Swift 常量由 `scripts/gen-contracts.py` 的 8 个生成器产出，`scripts/check-contracts.py` 校验 17 项，禁止手写契约副本
  - `contracts/data.json` 是持久化文件清单契约（含 `mesh/`、`summarize_last_run`、`runtime/*.json`、`snapshots/memory` 的归档标记）；宿主 `scripts/check-data-contract.py` 校验 `ArchiveScope` 双向一致
  - `workspaces.json` 写入经 `WorkspaceStore` 的 `flock`（损坏先隔离再抛错），细节见 `.claude/docs/architecture/workspace.md`

**模块文档**（改前必读，均在 `.claude/docs/architecture/`）：`python-layout.md`（Python 层/入口/wheel/prompts）、`panel-ui.md`（面板/EventBus/热键/Stage/OCR/内存）、`python-runtime.md`（进程守护/日志）、`token-proxy.md`、`llm-and-prompts.md`、`mcp-server.md`、`agent-mesh.md`、`project-graph.md`、`overview.md`、`terminal.md`、`workspace.md`、`config.md`、`contracts.md`、`portability.md`、`build.md`、`rss.md`、`retrieval.md`、`memory-brain.md`（记忆神经网/锚点/摘要）。

以下只列**每次改动都必须遵守的不变量**；原因与历史案例在对应文档里。

### 面板与 UI
- 面板零引用 PanelManager，只经 EventBus 发 requestShow/Close；PanelManager 是唯一 show/close 入口，栈顶优先，Stage 不入栈
- `didResignKey` 用 `DispatchQueue.main.async` 等通知链完再读 `NSApp.keyWindow`，不用 didResignActive
- 定向粘贴用 `tryToPerform` 沿响应链，兜底 `sendAction(to: nil)`；禁止直接对非文本 firstResponder `sendAction(paste:)`（SIGABRT）
- 跨模块通信走 EventBus，禁止直接持有对方引用
- `HotkeyManager.keyCodeMap` 覆盖 26 个字母 + 常用符号；`parse` 的 keyCode 用 Optional，**不能用 0 表示未匹配**
- 热键只在启动时 `registerAllHotkeys()` 注册，配置重载不重注册——改热键要重启 app
- Stage 拖放检测用 mouseDown/mouseUp 的 changeCount 快照对比，不能只看 hasContent（`.drag` 残留会误判）
- 请求封装类必须用 `RequestConfig` struct 收束全部控制参数
- i18n 唯一数据源 `Sources/Resources/<lang>.json`；Swift 访问器由 `scripts/gen-l10n.py` 生成到 `L10nKeys.swift`（禁止手改）；占位符只用 `{name}`/`{name:d}`/`{name:.Nf}`（禁 `%@`/`%ld`/`String(format:)`）；改 JSON 后重生成并跑 `gen-l10n.py --check` 与 `check-l10n-contract.py`；运行时切语言用 `refreshAllTitles()`
- Python 侧语言包由 agent-gateway 自持（`src/agent_gateway/locales/*.json`），本仓不生成、不校验
- MCP 服务必须 `json_response=False`（SSE），否则 `notifications/progress` 被静默丢弃

### 配置与设置
- 新增或修改配置键必须在同一次改动中同步：`default-config.yaml` → `ConfigTypes` 模型与解码 → `SettingsCatalog` + `Sources/App/Settings/` 表单与 i18n → `README.md`/`README.zh.md` → `AGENTS.md`、`.claude/CLAUDE.md`、`.claude/docs/architecture/config.md`；漏同步会触发 `SettingsModelTests` 与 `settings-check --coverage` 失败，详见 `.claude/rules/config-settings-sync.md`
- 验证配置改动必须跑 `bash scripts/run-tests.sh` 与 `bash scripts/e2e-settings.sh`（临时 `HOME` + `CFFIXED_USER_HOME`，不触碰生产配置）

### 类型化边界
- 跨语言 JSON/YAML 未知键树与配置读写统一走 `ConfigValue`；快照/归档/网络/SSE/CLI payload 用 `Codable` DTO 或 `ConfigValue`；生产与测试同口径禁止新增 `[String: Any]`、`as? [String: Any]` 与 `JSONSerialization`
- 动态访问门禁 `python3 scripts/check-dynamic-access.py` 扫描 `Sources/**/*.swift` 与 `Tests/**/*.swift`，白名单 `scripts/dynamic-access-allowlist.txt` 只减不增（生成契约文件豁免），已接入 `run-tests.sh`，细节见 `config.md`

### 符号提取（Scanner）
- 旧 `.utility/deps.sqlite` 扫描链已移除，**禁止重新引入**；项目索引只有 `graph.sqlite`，见 `project-graph.md`

### Python 运行时
- 多角色监督：`GatewayProcessSupervisor` 按 `memory-worker → scheduler-worker → gateway-edge` 启动，各角色独立崩溃重启、聚合状态 `MCPProcessManager.state`；`PythonDaemon` 支持 HTTP/UDS/注入式健康探测，角色参数含 entry/socket/port/ready signal/service/stop timeout/env 闭包
- **新增跨语言 env 必须同时加两个注入点**：`baseEnvironment()` 与 `taskEnvironmentOverrides()`（`.sh` 任务）；租户身份 `GATEWAY_TENANT_ID`/`GATEWAY_TENANT_ROOT`/`GATEWAY_USER_ID` 经共享 `tenantEnvironment()` 同时注入两点；配置面键由 gateway `core.config` 按 env → `agent-gateway.yaml` → 默认值解析，宿主不再注入 `config-surface` env；共享 Qdrant 服务经 `memory.qdrantUrl`/`memory.qdrantApiKey`（env `QDRANT_URL`/`QDRANT_API_KEY`）启用，本地模式保留 `qdrantPath`
- 端口解析必须缓存；显式配置 `port > 0` 始终优先、不走缓存
- `terminationHandler` 的身份判断 `process !== p` 必须放在 `isStopping` 之前；崩溃判据包含非零退出码；崩溃重启前先探测端口，健康则认领而非再 spawn
- 健康检查必须 `async/await` + `@MainActor`，禁止 `DispatchSemaphore`（阻塞主线程导致回调死锁）
- 应用退出必须走 `stopAndWait()`（并发等子进程死亡，整体 6s 上限）；异步 `stop()` 后立即退出会把子进程过继给 launchd 并继续占端口与 Qdrant 存储
- 进程按**模块名**启动（`GatewayEntry`），宿主侧不得出现 `.py` 路径；`GatewayEntry` 必须与 `contracts/entries.json` 一致（`scripts/check-gateway-entries.py`）；资源定位只经 `GatewayResources`
- 首启装 wheel：每步都要有超时；**extras 必须 import 通过才写戳**（pip 对未知 extra 只警告、退出码仍 0）；失败写 `.agent-gateway-broken` 标记，`isGatewayAvailable` 据此不注册定时任务
- 开发态默认用同级仓源码（`PYTHONPATH`），`UTILITY_GATEWAY_USE_WHEEL=1` 才切到 venv 里的 wheel——**打包产物只能靠这个开关在本地验证**

### Token Proxy
- 转发上游**不得透传客户端 `Accept-Encoding`**：`skip_headers` 排除 + `headers["Accept-Encoding"]` 显式声明，两处都要
- 规则注入必须注入**每一条**真实用户消息；含 tool_result 的消息必须插到**最后一个 tool_result 之后**，禁止 `insert(0)`
- 响应注记会被模型复述，请求侧必须剥离 assistant 消息里的注记行；响应注记不得追加到**单个 JSON 对象**的结构化回复，否则 `/goal` evaluator 报 `JSON validation failed`
- **分类器请求必须跳过全部内容改写并路由到配置的分类器模型**：`claude-classifier` profile（`skip_rewrites=true`）改 model 为 `modelProxy.classifierModel`（env `MODEL_PROXY_CLASSIFIER_MODEL`，启用代理时设置界面必填，空值不覆盖），跳过规则注入、tool_output_dedup、output_filter、note_strip 与响应注记；SSE/JSON 都跳过，协议转换与记录保留；新请求类型只加 profile；Claude 专属实现集中在 `proxy_claude_classifier.py`（`max_tokens<256` 提升到 256，空/无标签等异常响应重试上游一次，唯一 `<severity>N</severity>` 归一化，不可修原样透传 fail-closed 并记录不含正文的形态摘要），详见 `token-proxy.md`
- 协议判据优先取入口路径；`finish_reason → stop_reason` 映射是单一常量 `FINISH_REASON_MAP`（转换层兜底、记录层保留原样），反向用 `STOP_REASON_MAP_REVERSE`
- **上游端点路径必须按 provider 协议映射**（`PROVIDER_PATH_MAP` / `_provider_path`），禁止拿客户端入口路径直接拼 URL（上游 404）；anthropic provider 缺 `anthropic-version` 补默认值
- 转发入口 `/v1/*`、`/open/*`、`/raw/*` 共用 handler，路径在 `_upstream_path` 归一；`/raw` 透明，跳过全部内容改写，其余能力照常

### LLM 调用与提示词
- Python 侧唯一 LLM 出口是 `llm_client.py`；配置唯一消费入口是 `core.config`（**显式 env → `agent-gateway.yaml` → 调用方 default**），不得别处直读配置或另设默认；改动在 agent-gateway 仓验证
- LLM 传输稳定性跨 Swift/Python 对齐：失败分类同名（Swift 直连不做 empty/truncated/no_choices/no_content 严格内容校验）；瞬时故障（四类 timeout、connection/protocol、429/5xx）才可重试，总尝试 ≤2 且仅后台开启，默认单次且禁止与调用方重试环叠加；400/401/402/403 不重试；超时走 `llm.timeout` / `ConfigDefaults.defaultAITimeout`；失败日志为结构化 JSON（`llm_client.log`、`debug.log` `[llm]`）
- 系统提示词不以 `role=system` 发送：经 `compose_user_prompt` / Swift `PromptManager.composeUserPrompt` 折叠为单条 user 消息（`---system_prompts` 与 `---content` 包裹，系统提示词为空时保持纯正文）
- `LLMTarget.ready` 与 `configured` 别混；**api_key 为空是合法的**（透传客户端 key）
- 提示词在 gateway 仓 `prompts/<lang>/<feature>.md`，打包拷到 `Sources/Gateway/prompts/`；目录优先级：用户覆盖（`~/.config/utility/prompts/`，语言无关）→ 内置（当前语言 → `zh-Hans` 基线）
- 提示词清单与分组元数据由 `contracts/prompts.json` 导出（`group`、`group_metadata` 的 id/order/runtime）；新增/删除提示词或分组须重导并运行 `check-prompts-contract.py` 与设置页分组文案；Swift 分组由 `PromptGroups.generated.swift` 生成
- 设置页「提示词模板」可编辑全部 28 个提示词，覆盖唯一落盘 `~/.config/utility/prompts/<feature>.md`（恢复默认移入废纸篓）；旧 `translation.prompt`/`prompts.templates` 启动迁移后移除，不得重新引入内联模板配置键
- gateway 侧提示词保存后由宿主调用 `POST /api/prompts/reload` 清 `prompt_loader` 缓存；渲染**禁用** `str.format` / 逐 key 替换，必须按名字**一次性**替换；语言唯一判据 `L10n.resolvedLanguage()` / `GATEWAY_LANG`
- 工具描述与参数描述固定英文，不进语言目录；参数描述只做 `inputSchema.description`，未登记的键抛 `MissingParamText`；`param.memory_content` 与 `TOOL_DESCRIPTIONS["remember"]` 必须同为三要素口径；`context` 只写情境/背景，**禁止**验证状态、待办与「为什么保留」类备注，`param.memory_context` 与 remember 描述同口径
- 翻译请求必须 `thinking: enabled` + `reasoningEffort: low`；`target=auto` 输出为空或与可翻译输入相同时用固定方向重试一次（`TranslationRetryPolicy`），代码/URL/数字/缩写不重试

### MCP 服务（server.py）
- 记忆覆盖必须「先 add 成功后软标记旧条」，禁止先 delete；禁止原地更新正文；消费方用 `processed & (bit0|bit1)` 跳过已沉淀/已作废条目
- 图节点 metadata 由 `link.record_hot_memory` 的 `node_meta` 白名单**整块覆盖**：新增要持久化的节点字段必须同时进白名单，否则下一次写入即丢
- 摘要折叠：`_write_memory` 去重命中时返回既有节点 id，折叠方必须把它排除出归档名单；层级上限 3，达顶的节点不再折叠但仍占预算名额
- 归档条目物理迁出：归档 pass 无条件复制到同存储 `<hot>_archive` collection、校验 payload 后删除热层点；`GET/POST /api/memories/archive` 仅支持 `run`/`rollback`，无开关与配置键；`memory_get`、状态设置/恢复、supersede、processed 位与 purge 感知归档层，恢复 active 带向量搬回热层
- 记忆快照：Qdrant 热/归档/冷层导出到 `data/snapshots/memory`（schema `agent-gateway/memory-snapshot/v1`，manifest 必需字段来自 `memory.json`）；共享 Qdrant 模式下只导出当前租户 collection，外部集合在恢复前被拒绝；导入先由 `MemorySnapshotValidator` 校验 complete、embedder model/tag/dims/identity、集合点数与分片，再经 `memorySnapshot` CLI 或 `/api/memory/snapshot/{export,restore}` 恢复，恢复后自动触发投影对账；缺快照/不完整/维度或点数不符必须拒绝并映射为本地化错误
- 调度状态：`TaskStatusSnapshot` 字段与 `memory.json` 的 `schedule.task_fields` 一致，任务状态值来自 `ProtocolConventions.DomainStatus.ScheduleRunStatus`；`/api/memory/schedules` 为只读入口
- 冷层集合维度不一致：`logger.error` + **禁用冷层**，不拒绝启动
- 同义词只来自用户配置 `server.mcp.synonyms`（`MCP_SYNONYMS` 仅 env 覆盖，无内置表），查询词扩展时并入 `split_terms`；工具默认值 = 内置默认 + 用户增量；配置键与 env 映射以 `config.json` 为准；schema 的 `default` 与 handler 兜底必须同源（`arg_default()`）；整数参数一律经 `_int_arg`；MCP 层文案统一英文，重复文案必须走常量
- `websearch_engine` 内置：`search/engines.py` → `fetch/http.py` → `markdown/html.py`，`web_search.py` 只是兼容 facade
- `read_url` 内置（取代 `read` skill）：本地优先，`use_proxy=true` 才走 defuddle/jina；失败必须返回 `ok:false` + `error_code` + `attempts`，禁止把登录壳或空内容当成功；页面读取不要把 `Enable JavaScript` 当挑战页（只有搜索引擎请求启用 `detect_challenge`），结构容器 `html/body/main/article` 不得被 boilerplate 规则跳过
- `read_url` 渲染兜底只由 `/api/read` 的 `render:true` 触发，MCP 工具不暴露；命令经 `GATEWAY_RENDER_PROVIDER` 注入（`baseEnvironment` 与 `taskEnvironmentOverrides` 两处），渲染输出 HTML 交 `extract_article`，Swift 侧不得另做 HTML→Markdown

### Agent Mesh
- 服务卡 `ready` 必须由主会话前台进程名匹配 `start_command` 首个 token 派生（`MeshAgentState`）；空 shell 是 `offline`，未配置启动命令的工作区始终 offline
- `kind=task` / `reply` 注入主会话为单行提示词；task 附 `reply_to` 回执指令，reply 不附（防回执乒乓）
- 向 agent TUI 注入命令分两步：先发文本，再补两次 `Enter`（TUI 会把批内换行当粘贴内容）

### 记忆神经网（memory brain）
- `neurons.centroid` 必须与 `EMBEDDER_MODEL` 同源同维；换模型先跑 `memory_centroids.py`（`VACUUM INTO` 备份）再 `--sparse --force`，否则图按维度分裂
- 建边写入权重用原始余弦、门槛由 `retrieval.network.minSynapseWeight` 配置；高置信自动接受是已回滚的临时策略，禁止恢复默认；桥接边 `kind='bridge'` 绕过门槛、归档后可复活；`llm_skipped` 时必须告警
- naive 时间戳代表本地时间，读取统一经 `forgetting.as_utc` 转 UTC；新写入必须带时区；冷层摘要 `importance` 取源记忆最高值（无源回退 5）
- 锚点与摘要：schema 演进 v7→v13（v7 `memory_edges(type='fact')` 锚点列与部分索引、v8 `anchors.role`/`entity_aliases.role/source`、v9 `fact_embeddings`、v10 `anchor_summaries`、v11 `idx_nodes_episode` 表达式索引、v12 `scopes`/`networks` 表与各表 `scope_id` 列及旧数据默认个人 scope 回填、v13 `entities`/`anchors`/`entity_aliases` 的 `owner_user_id` 与共享 scope self 按用户隔离/旧共享 self 重建或降级 `legacy_self`，每版启动前 `pre-vN` 备份）、单一隐式自我锚点 `role='self'`/`self_ref`、跨语种第一人称归一、事实抽取只用原始 content、单值 slot 按 `functional` 关闭旧边、`anchor_worthy` 三态（NULL fail-closed + 小时 tick 自动重判）、本地相关性（字面/画像先验/向量粗筛 + CrossEncoder 重排 + 降级）、`related_profiles` 最多三跳、摘要 delta 缓存/显式运行时/只读状态接口、摘要不注入 recall；完整不变量与字段见 `memory-brain.md`
- recall 词面兜底与别名匹配见 `retrieval.md`（`LexicalMemoryArm` 全量扫描、`rerank_rescued`/`weak_match`、`SemanticArm` 查 `entity_aliases` 与 `entity_hit`）

### 多租户与项目配置（阶段 3）
- 项目声明配置固定 `<project_root>/.agent-gateway/config.json`（v1 顶层 / v2 `graph.*`，v2 新增 `ownership`/`memory`）由 `ScannerConfig` 读取；`memory.scope` 按 scope 格式校验，非法值整体回退默认；gateway 项目状态默认位于 `<tenant_root>/projects/<sha256(realpath(root))[:16]>/`，`graph.stateDir`/`GATEWAY_PROJECT_DIR` 仅允许相对路径；命名租户必须匹配 `ownership.tenant`；`projectSummary` 只展示脱敏归属。
- 项目必须在 gateway 租户 `projects.json`（`project_id`/`root`/`tenant_id`，不含 `scope_id`）或租户配置 `projects` 登记；local 工作区由 `WorkspaceProjectRegistry` 在应用启动、首次加载及工作区增删时自动登记（保留手工条目，旧文件中的 `scope_id` 忽略且不再写回）；`project_lookup`/`project_impact` 只接受 `project_id` 或登记路径，越界返回 `project_path_denied`。
- 桌面宿主边界：utility app 始终是本地单租户 `local`（`tenantEnvironment()` 只注入 `GATEWAY_TENANT_ID=local`/root/user，不注入 `GATEWAY_TENANTS`），多租户 JWT/成员/supervisor 部署仅由独立 `agent-gateway` 网关承担，宿主不提供多租户入口。
- gateway 契约 `contracts/*.json` 变更后需逐字节同步 `Sources/Gateway/` 并运行 `gen-contracts.py` / `gen-contracts.py --check`、`check-contracts.py`。
- `ProviderConfig.aliases` 对应 gateway proxy provider `aliases`（别名 → 真实模型名）；请求命中别名时路由到该 provider 并将上游模型改写为真实模型，`route_reason=alias_match`、`api_usage.requested_model` 与 `model` 分别记录请求/真实模型。

## 设计原则
- 最小暴露：内部实现 private/fileprivate，仅暴露必要 public/internal API；不在 AppDelegate 暴露内部属性
- 解耦：视图与逻辑分离，Service/Manager 不依赖 NSView/NSWindow/NSViewController；`PasteHelper`/`SelectedTextService`/`Translator`/`OCRService` 无视图依赖
- 单一调用：核心逻辑不依赖 UI 上下文，可直接从 CLI 或无头模式调用
- 拒绝猜测：看不懂代码先查 `git log`，仍看不出问用户；Bug 修复依赖现实调试信息，禁止猜测修改

## Agent 基座
- 状态：`.agent/status.md`（每次任务开始读一次，只读目标与阻塞）
- 决策与教训：`.agent/decisions.md`、`.agent/lessons.md`
- 环境与驱动方式：`.agent/environment.md`
- 领域：`.agent/domains/macos-desktop-app.md`、`.agent/domains/terminal-integration.md`
- 规则（权威正文 `.agent/rules/`）：`{testing,engineering,design,vcs,ui,observability,documentation,documentation-audience,generalization,protocolization,collaboration}.md`；`.claude/rules/*.md` 只保留 `paths` 并指向 `.agent/rules/`
- 技能：权威正文 `.agent/skills/{build,hunt,review,learn,upgrade,steward,sandbox}/SKILL.md`；`.claude/skills/*/SKILL.md` 只做指针
- 知识索引：`.agent/knowledge/README.md`
- 体检与隔离：`.agent/agent-health.md`、`.agent/sandbox.md`；钩子 `.claude/hooks/agent-maintenance.sh`（SessionStart）

## 维护约束
- 改动须通过 `python3 scripts/check-overfitting.py`；定义见 `.claude/rules/overfitting.md`
- 真实私人信息禁止写入仓库跟踪文件、文档与提交记录，只用合成占位；见 `.claude/rules/privacy.md`
- 修复、发布、重构或用户纠正后运行 `learn`，无新事实不记录
- 体检报告过期或增删 agent 资产前运行 `steward`，不触碰业务代码
- 集成与端到端验证前用 `sandbox` 建一次性环境，禁用生产凭据与数据
- 记忆、规则与用户当次修正冲突时停止确认，旧条目标记 superseded
- 证据分级（TST-07）：L1 存在性、L2 行为、L3 端到端；汇报必须标注，未达 L3 列出待验项
- 架构与逻辑升级一次到位：不降级、不保留旧架构旧逻辑、不做兼容回退、不加开关或配置项

## 未来规划
- **仓边界（2026-10-26 定）**：Python 能力层迁往独立仓 `agent-gateway`（随 app 分发 wheel，首启装 venv）；服务端与 RN/Expo 在独立 workspace 仓（Node/TS）。**禁止在本仓新增服务端、Agent、移动端代码**，也禁止把 Python 层再做成本仓内"多包"；`Sources/MCPScripts` 已删除
- Orchestrate 代码已移除（2026-08-03），设计沉淀见 `.agent/plans/legacy/{agent-orchestrate,design-notes}.md`
- devflow 研发编排（云效需求拉取 → 子会话 → 状态流转 → 汇报）为当前落地方向
- MCP 移植、Agent 寄生模式已完成；项目依赖图持续维护
