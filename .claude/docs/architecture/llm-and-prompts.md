# LLM 调用与提示词（llm_client / prompt_loader / tool_text）

> Python 源码在独立仓 `agent-gateway`（`src/agent_gateway/`）；本仓只有 Swift 宿主与打包时的 wheel。文中 `llm_client` 指 `llm/client.py`（日志 channel 名仍为 `llm_client`），`prompt_loader`/`tool_text` 指 `core/prompt_loader.py`/`core/tool_text.py`。

> 从 `.claude/CLAUDE.md` 分层迁出（2026-10-18），内容逐字保留。
> 修改对应模块前先读本文件；CLAUDE.md 只保留必须遵守的不变量。

### Python LLM 调用统一入口（`llm/client.py`）
- Python 侧**唯一 LLM 出口**。此前三处各自实现「读配置 → 拼 body/头 → POST → 取 content → 异常吞掉」：`summary_llm._llm_chat`（同步 httpx）、`server._check_contradiction`（异步 httpx）、`proxy_usage.UsageFieldResolver._ask_model`（异步 aiohttp）
- **不统一调用风格**：`chat`（同步 httpx）/ `achat`（异步，每次新建 `AsyncClient`——连接池绑定 event loop，本模块被两个进程导入，共享实例是偶发故障源）。强行同步化会卡死事件循环，强行异步化要改 summarize 全部调用链
- **配置唯一来源 gateway `core.config`**（显式 env → `agent-gateway.yaml` → 调用方默认），本模块不持默认值；`proxy_usage` 的 `LLM_API_URL/LLM_API_KEY/LLM_MODEL` 三个别名已删除
- **系统提示词统一折叠进用户消息**：`llm_client.compose_user_prompt` 把 `system` 与正文合成单条 `user` 消息，不再发送 `role=system`；格式为 `---system_prompts\n{system}\n---system_prompts\n\n---content\n{content}\n---content`，`system` 为空时保持纯正文。Swift 直连请求使用同格式的 `PromptManager.composeUserPrompt`，两侧格式一致
- **内部调用只填模型名 + 代理严格路由**：`llm_client` 统一 POST `llm_proxy_base_url(config)` 即 `http://127.0.0.1:<MODEL_PROXY_PORT>/raw/v1/chat/completions`（端口：显式 `MODEL_PROXY_PORT` → `agent-gateway.yaml server.proxy.port` → 严格模式默认 8613），携带 `X-Gateway-Internal-Route: strict` 与 `X-Gateway-Internal-Token`（`GATEWAY_INTERNAL_TOKEN` 环境变量，存在时）。无 `Authorization`、无 api_key；provider 的 `apiKey` 只在 `server.proxy.providers` 中，由代理转发时替换。`/raw` 跳过内容改写，仍执行路由、协议转换与用量记录。`LLMTarget.ready`/`configured` 都只要求 endpoint+model 齐备；endpoint 为本地代理时不再需要密钥，空模型时报告 `LLM model not configured (ai.model)`。严格路由未命中任何 provider 的 `models`/`aliases` 时，代理返回 400 `model_not_routed`，不回退 `providers[0]`；内部 token/route 头不转发上游
- **协议差异按 `api_format` 分派**：鉴权头（`Bearer` ↔ `x-api-key` + `anthropic-version`）、响应取文本（`choices[0].message.content` ↔ `content[0].text`）。取文本的失败语义**有意不一致**：openai 缺 `choices` → `None`（失败），anthropic 缺 `content` → `""`（分类器既有语义：空答案）
- **关思考按协议发字段**：`disable_thinking` 时所有协议都发 `thinking: {type: disabled}`；非 anthropic 追加 `reasoning_effort: none` 并删 `output_config`。MiMo 等 OpenAI 兼容端点不认 `enable_thinking=false`，只认 `thinking`，两种形态同时发送可覆盖两类端点；`extra_body` 只放调用方明确的 provider 私有扩展
- `max_tokens` 包含推理 token：推理未被关闭时，模型会把预算烧在 reasoning 上并返回空内容（`finish_reason=length`），长输出调用方不要只靠调大预算
- **重试策略是单一权威**：`RetryPolicy(max_attempts, base_delay)` 总尝试上限 2（构造 clamp 1..2），仅瞬时故障（四类 timeout/connection/protocol/429/5xx）重试，400/401/402/403 与其他错误不重试；默认 `SINGLE_ATTEMPT` 单次，仅后台任务显式传 `BACKGROUND_RETRY` / `background: true`，禁止与自带重试环调用方叠加；`DEFAULT_RETRY_503_MAX/DELAY` 仍供 `token_proxy` 主转发路径复用。Swift `OpenAIClient` + `LLMCallPolicy` 对齐传输/HTTP 失败分类、≤2 总尝试与结构化日志（输出到 `debug.log` 的 `[llm] {json}`；Swift 经代理的调用不产生 empty/truncated/no_choices/no_content 严格内容校验分类）
- 失败日志统一为结构化 JSON lines `~/.cache/utility/llm_client.log`：事件 `llm_call_ok`/`llm_call_retry`/`llm_call_failed`/`llm_not_configured`，字段 `timestamp`/`msg`/`label`/`kind`/`status`/`error`/`attempt`/`attempts`/`duration_ms`/`delay_ms`/`retryable`；失败分类 `FailureKind`（与 Swift `LLMFailureKind` 同名 rawValue）细分 `unconfigured`、`timeout_read`/`timeout_connect`/`timeout_write`/`timeout_pool`、`connection`、`protocol`、`http_auth`/`http_quota`/`http_rate_limit`/`http_client`/`http_server`、`invalid_response`、`no_choices`、`no_content`、`empty`、`truncated`、`unknown`；调用方 `raw is None` 不得误报 invalid JSON
- **超时单一来源**：`config.yaml ai.llmTimeout` → `agent-gateway.yaml llm.timeout` → gateway `core.config`（env `AI_LLM_TIMEOUT` 仅覆盖） → `llm_client.DEFAULT_SYNC_TIMEOUT`（`llm_timeout()` 动态解析）→ summarize 侧常量引用它。模型名来源为 `config.yaml ai.model` → `agent-gateway.yaml llm.model` → env `SUMMARY_MODEL`。**缺省/非数字/非正值一律回退默认 120**（与 Swift `OpenAIClient.init` 的 `timeout > 0` 约定一致）。httpx 使用分阶段超时：connect 上限 2s、read/write/pool 取 `llm.timeout`；记忆后台任务统一走 `llm.timeout` 不得硬编码（已移除 entity_merge 8s 与 60/90s 常量），分类器/resolver 保留显式超时。锚点相关性已改为完全本地、不调用 LLM，不再有独立 LLM 超时或失败冷却配置
- **⚠️ 两个超时别混**：`ai.llmTimeout`（`ConfigDefaults.llmTimeout`）= Python 侧 LLM 单次推理超时，经 `llm.timeout` 消费；Swift `OpenAIClient` 的请求超时走 `ConfigDefaults.defaultAITimeout`（`OpenAIClient.init` 未显式传 `timeout` 时的回退），不读任何配置项。两者默认值恰好都是 120，合并会让一侧调整意外改动另一侧
- ⚠️ **坑：类内同名方法会静默覆盖**——新写的 `_classify` 覆盖了已有的 `_classify(turns)`，调用方拿到的是 `TypeError: missing 3 required positional arguments`，且只在运行到该路径时才暴露。新方法命名要避开既有名（现为 `_classify_with_provider`）
- 契约由 gateway 导出 `contracts/prompts.json`（含 `file_sha256`、loader 目录优先级、reload 端点与 `llm.system_prompt_folding` 分隔符；`llm.retry`、`llm.failure_kinds`、`llm.status_classification` 来自 `core/llm_contract.py`）；宿主 `GatewayPromptContract` 由 `scripts/gen-domain-contracts.py` 生成，提供 `systemPromptFoldFormat`、`llmMaxRetryAttempts`、`llmRetryBaseDelay`、`llmRetryableKinds`、`llmFailureKinds`、`llmHttp*` 常量，`LLMFailureKind`/`LLMRetryPolicy`/`PromptManager.composeUserPrompt` 只消费生成常量，`check_contracts.py` 校验文件哈希、生成常量与折叠格式

### 提示词外置（`core/prompt_loader.py` + `PromptManager.swift` + `prompts/`）
- 提示词**不再写死在代码里**：Python 侧全部模板（含记忆网络的 `neuron_link`/`entity_extract`/`replay_sequence`/`consolidate`/`prune_rules`，清单以 gateway 仓 `prompts/<lang>/` 目录为准）与 Swift 侧 5 个（`translate`/`translate_auto`/`rss_digest`/`rss_summary`/`rss_titles`）都在 gateway 仓的 `prompts/<lang>/<feature>.md`，打包时拷进 `Sources/Gateway/prompts/`，随 `.copy("Gateway")` 分发（bundle 内 `Gateway/prompts/...`）。**system 与 user 各占一份文件**——`quality_judge` 的 user 前缀原先硬编码为 `f"记忆内容：\n{text}"`，英文环境下会变成「中文前缀 + 英文 system」
- 原内联的用量字段解析与 `/api/summarize` 提示词已外置到 `other` 分组：`usage_resolver`、`summarize_text`、`summarize_default_instruction`
- **两侧共用同一目录、同一契约**：改一句提示词、加一个语言，在 Swift 与 Python 是同一件事。Swift `PromptManager.parseTemplate` 与 `prompt_loader.parse_template` 逐条对齐（front-matter 键、name 校验、placeholders 双向自校验、渲染规则）
- **目录优先级**：`<配置域>/prompts/<feature>.md`（用户覆盖，**与语言无关**）→ 内置 `Gateway/prompts/<lang>/<feature>.md`（按当前语言 → `zh-Hans` 基线）。两处的语言维度**有意不同**：内置面向「使用者可能是不同母语的人」，用户覆盖是**用户自己控制**的一份文件——写 prompt 的人只有一种母语，让它「放哪个目录」取决于界面语言既无意义、又会因切换语言而失效。配置域复用**既有** env 契约：Swift 注入的 `GATEWAY_HOME` 就是 `~/.config/utility`，故不新增 env 项。Swift 侧同序（`PromptManager.candidatePaths`，候选元组第二项 `nil` = 语言无关、不报语言回退），两侧顺序必须一致——否则会出现「Python 用了用户覆盖、Swift 用了内置」这种没法解释的组合
- **资源定位唯一来源**：`GatewayResources.path(relative:)`（bundle `Gateway/` → 本仓 `Sources/Gateway/` → 同级仓）。`PromptManager` 与首启安装都走它——两处各写一份 bundle 路径推导时，改了布局只改一处、另一处**静默读不到文件**（脚本表现为功能不可用，提示词表现为悄悄回退成兜底文案）
- **契约**（front-matter，扁平键、无 YAML 依赖）：`name`（必须与 feature 同名，防文件放错位置静默生效）、`placeholders`（与正文实际占位符**双向**自校验；Python 缺实参 → 抛 `PromptLoadError`，Swift → error 日志 + `{占位符}` 原样保留，多传只 warning）、`json_keys`（期望模型输出的键，空=未声明；Swift 侧无消费方，仅登记）
- **渲染禁用 `str.format` / 逐 key 替换**：提示词里大量出现 JSON 花括号（`{"action": "merge"}`），format 会当成占位符。两侧统一为「按名字**一次性**替换」——未登记的 `{...}` 原样保留，且替换进来的值不会被后续轮次误伤（逐 key `replacingOccurrences` 会让值里的 `{target}` 被二次替换）
- **加载失败链**：用户覆盖文件不合法（name 不符 / placeholders 声明与实际不符）→ error 日志 + **继续找下一个候选**（用户改坏了不该让功能停摆）；Python 侧内置也读不到 → 抛 `PromptLoadError`（安装损坏属开发期错误，静默给空提示词更糟）；Swift 侧最后回退 `L10n`（见下条）
- **Swift 的 L10n 兜底不是第二份文案**：`Resources/<lang>.json` 的 `prompt.translate` / `prompt.translate_auto` 只在 `Gateway/prompts/` 缺失（安装不完整）时启用——那时发一段空 system prompt 比直接失败更难排查（表现为「模型答非所问」而非「翻译报错」）。两层内容由 gateway 仓的契约脚本断言（strip 后相等），不会漂移
- **语言**：`general.language` → `L10n.resolvedLanguage()`（**唯一判据**，Swift `L10n.setup()` 与注入 Python 的 `GATEWAY_LANG` 同源）→ 选目录；该语言缺该文件 → 回退 `zh-Hans` 基线 + warning（未翻译不该让功能停摆，但不能静默）。基线常量两侧同值（`PromptManager.fallbackLanguage` / `prompt_loader.FALLBACK_LANG`）由契约脚本断言。**现状**：`prompts/zh-Hans` 与 `prompts/en` 各 28 个模板文件（含 `quality_judge` 的 system/user 两份），未翻译的语言如 `ja` 回退中文基线并记 warning
- **迁移方式是 AST 逐字提取**（脚手架在 /tmp，未入库）：提示词差一个标点不会报错、只会静默改变模型行为，故用 `ast.Constant.value`（**已解码**，f-string 里的 `{{` 在 AST 里就是 `{`）展平出「渲染后文本 + {占位符}」，并留快照做逐字比对。复杂插值（`group.get('topic','')` 等）登记进映射表转为语义占位符，未登记则脚手架直接失败。Swift 2 个由 `Resources/<lang>.json` 直接迁移（既有文本，非重写），生成脚本回读断言正文逐字一致
- **解析失败可观测**：`_llm_json(..., feature=...)` 在两次都解析不出 JSON 时记 `PROMPT_JSON_PARSE`；解析成功但缺模板声明的 `json_keys` 时记 `PROMPT_JSON_MISS`（**不改返回值**——缺键是「模型没按契约输出」，是否当失败由调用方定）
- **契约校验脚本第 5 组**：断言 `prompts/<lang>/` 下的全部模板都被**生产解析器**（`prompt_loader.parse_template`）接受、占位符与基线登记一致、翻译版的 `json_keys` 与基线一致；Swift 侧有 L10n 兜底的两个 feature 还要求正文与 `Resources/<lang>.json` 逐字一致；基线语言两侧同值。基线语言**强制齐全**（它是其它语言的回退目标），`en` 按存在性校验——渐进补译是正常节奏。两个设计要点：解析取自**入参文本**而非重读磁盘（否则自检喂不进「假设的坏文件」，变异会静默无效）；遍历**期望集合**（语言 × feature）而非入参字典的键（否则「模板漏发」会因 key 消失而被静静漏掉）
- **翻译不能改结构**：占位符名、JSON 契约键（`"judge":`、`"relation":` 这些会被代码解析的键）在译文里必须原样保留——译文改名不会报错，只会在运行期表现为「渲染缺参」或「模型没按契约输出却检测不出来」。故 `json_keys` 有跨语言一致性断言，占位符有「与基线登记一致」断言

### 提示词清单协议与可视化设置（PromptCatalog.swift + PromptSettings）

- gateway `prompt_catalog.py` 扫描 `prompts/<lang>/<feature>.md`，要求每个文件 front-matter 声明 `group`（`translation`/`rss`/`memory_summary`/`memory_brain`/`memory_anchor`/`quality`/`other`），基线与 `en` 的 `group`/`placeholders`/`json_keys` 必须一致，`--export-contracts` 同时导出 `contracts/prompts.json`（key/group/placeholders/json_keys/languages）与 `group_metadata`（id/order/runtime，唯一来源 `PROMPT_GROUP_SPECS`）
- 宿主 `PromptCatalog` 读取 `Gateway/prompts.json`（开发态优先同级仓 `contracts/`）并按 `GatewayPromptContract`（`overrideDirName`/`reloadEndpoint`/分隔符）校验后渲染设置页；`PromptDraftStore` 保存覆盖文件、恢复默认移入废纸篓；`scripts/check-prompts-contract.py` 双向校验契约、提示词文件、`PromptCatalog.swift` 分组与中英文文案，缺失即失败
- 覆盖层唯一位置 `~/.config/utility/prompts/<feature>.md`；旧 `translation.prompt` 与 `prompts.templates` 已移除，不提供兼容读取
- 保存 gateway 侧提示词（runtime=gateway 分组）后宿主调用 `POST /api/prompts/reload` → `prompt_loader.clear_cache()`；Swift 侧提示词无缓存，下次调用即生效
- 设置页文本域默认显示当前语种内置正文；存在合法覆盖文件才显示「已自定义」徽标（无「使用内置」徽标）；存在覆盖或草稿与内置不同时显示小号有边框「恢复默认」按钮。校验规则：非空、≤256 KB、占位符集合与契约一致、正文包含声明的每个 `"json_key"`；不通过显示红色 danger 文案并阻断保存
- Swift 翻译走本地代理 raw 入口：`Translator` 校验 `ai.model` 非空（`missingModel`）且代理启用（`proxyDisabled`），用 `TokenProxyManager.internalProxyHeaders`（内部 token + strict route）与 `proxyBaseURL = http://127.0.0.1:<currentPort>/raw/v1` 调 `OpenAIClient`（不再持有 API key，额外 headers 可注入）；翻译请求空白输入在模型/代理校验与发请求前短路返回空字符串（回调与 async 入口一致），不产生 LLM 请求

### 工具描述与参数描述（固定英文，`core/tool_text.py`）
- **工具描述**：`server.TOOL_DESCRIPTIONS` 是唯一来源，固定英文、无外部覆盖渠道（`DESCRIPTIONS.md` 机制已移除）
- **参数描述**：`tool_text.PARAM_DESCRIPTIONS` 固定英文，按语义键（`param.<name>`）定义；同一文案被多个工具复用时只写一份（`param.memory_content` ×2、`param.max_results` ×6）
- 两者都不进 `Sources/Resources/<lang>.json`，`GATEWAY_LANG` 只影响提示词与用户界面，MCP 层不随语言切换
- 工具描述只写**触发条件与用途**；参数级说明放在参数描述里（如 `project_lookup` 的查询语义归 `param.graph_query`）
- `param_text(key)` 查表；未登记的键抛 `MissingParamText`（`MissingText` 的别名），不回退成键名——静默回退会把内部标识当文案发给模型
- **契约第 6 组**（静态 AST，不 import server.py——它导入即拉起 mem0/qdrant）：`handle_list_tools()` 内所有 `"description"` 必须经 `param_text(...)` 取，裸字面量与「无法判定的形式」都算违反；引用的键必须存在、表中不得有孤儿键。看的是 dict 的 `"description"` 键，工具级 `Tool(description=...)` 是关键字参数、天然在范围外
- **`param.memory_content` 与 `TOOL_DESCRIPTIONS["remember"]` 必须同为三要素口径**（场景/决策/演进）：两处描述的是同一段模型行为，分叉时模型收到两套要求
- **`context` 只写情境/背景**（触发问题、何时何地适用、关联项），禁止验证状态、待办与「为什么保留」类备注；`param.memory_context` 与 remember 描述必须同口径
- 翻译请求必须 `thinking: enabled` + `reasoningEffort: low`；关闭思考会让模型在 auto 模式对短词/中英混合句原样返回。`target=auto` 输出为空或与可翻译输入相同时用固定方向重试一次（`TranslationRetryPolicy`），代码/URL/数字/缩写不重试
