# 配置加载（ConfigTypes / ConfigManager）

> 从 `AGENTS.md` 分层迁出（2026-11-03），内容逐字保留。
> 修改配置模型前先读本文件。

- 所有字段 `decodeIfPresent`（避免缺少 key 导致 crash）
- YAML key 必须与 struct property 名完全相同
  - ⚠️ **Yams 的 `YAMLDecoder` 不做键名转换**（源码核实：无 `keyDecodingStrategy`，`_KeyedDecodingContainer` 直接用 `key.stringValue` 查表）。写成 snake_case 的 key **不会报错，只会静默回退到默认值**——历史上 `max_retries`/`retry_delay_ms`/`timeout_ms`/`default_tier` 四个键因此从未生效（默认值恰好相同所以没暴露）。新增配置项后要确认它真的进了二进制：`strings .build/debug/utility | grep <propertyName>`
  - ⚠️ **嵌套段必须用嵌套 struct 承接**：模板写 `mcp.neuron:` 而 struct 用平铺属性时，整块键静默失效；2026-11-11 实测 10 个 neuron 键从未生效，保存时嵌套块还会被丢弃。`readConfigOrDefault` 解码失败会回退到内置模板，进一步掩盖问题。新增段后补一条「值与默认值不同」的解码测试，默认值相等测不出来。
  - `modelProxy.clientText` 支持 `replaceDefaults`：为 true 时不再合并 Python 内置的注入文本表，仅使用配置列表；默认 false 保持增量合并。安全分类器适配器由 `modelProxy.classifierAdapters` 列表声明（每项含 `id`、`name`、`builtin`、`enabled`、`apiFormat`、`clients`、`request`、`extract`、`response`、`rewriteInstruction`；`request.rewritePrompt` 控制升级到上游时是否做精简改写，`request.localOnly` 为 true 时本地规则引擎全量接管（未命中/升级/解析失败/引擎异常按默认拦截分类拦截，不调上游模型，默认 false），`request.temperature` 控制分类请求采样温度，默认 0），默认模板内置 Claude Code 项，所有适配器共享 `~/.config/utility/classifier/` 通用规则。
- 配置键只用 camelCase；旧 snake_case 别名与 `ConfigTypes.decodeAny` 已移除，配置结构统一经 `CodingKeys` 解码，可容错字段经 `decodeOr` 回退默认值
- `modelProxy.strictRouting` 写入 `agent-gateway.yaml` 的 `server.proxy.strictRouting`（默认 `false`，gateway 经 env `MODEL_PROXY_STRICT_ROUTING` 覆盖）；开启后未命中任何 provider `aliases`/`models` 的请求返回 400 `model_not_routed`，不回退 `providers[0]`；与单次请求内部头 `X-Gateway-Internal-Route: strict` 逻辑合并（任一开启即严格）
- `modelProxy.classifierModel` 写入 `agent-gateway.yaml` 的 `server.proxy.classifierModel`，gateway 经统一 config 入口读取（env `MODEL_PROXY_CLASSIFIER_MODEL` 仅作覆盖）；空串表示不覆盖分类器请求模型，默认值只在默认模板与 `ConfigTypes` 回退中出现，agent-gateway 源码不写死模型名
- `modelProxy.classifierAdapters` 写入 `server.proxy.classifierAdapters`，网关 `core.config` 转为小写下划线 JSON 经 `MODEL_PROXY_CLASSIFIER_ADAPTERS` 注入；旧 `modelProxy.clientAccel` / `server.proxy.clientAccel` 已移除，`ConfigManager.removedLegacyPaths` 与 `GatewayConfigWriter` 分别清理旧键，`utility config --migrate` 从默认模板补齐 `classifierAdapters`
- 默认值唯一来源是 `Sources/Resources/default-config.yaml`；用户配置只做覆盖，新增键先加默认段再改解码
- 已移除 `general.httpTimeout` 与 `general.httpRetryCount`：LLM 超时由 `ai.llmTimeout`（gateway `llm.timeout`）与 Swift `ConfigDefaults.defaultAITimeout` 承担；旧配置键按 Codable 未知键忽略，`mergeUnknownKeys` 保存时会保留
- `ai` 只保留 `ai.model`（模型名）与 `ai.llmTimeout`；`ai.baseURL`/`ai.apiKey` 已移除，写入 gateway 的 `llm` 也只有 `model`/`timeout`。翻译与网关内部 LLM 均按模型名经本地模型代理路由，提供方地址与密钥只存在于 `modelProxy.providers`。`GatewayConfigWriter` 写 gateway 配置时移除遗留 `llm.apiKey`/`llm.baseURL`；`ConfigManager.mergeUnknownKeys` 的 `removedLegacyPaths` 在宿主保存配置时移除 `ai.baseURL`/`ai.apiKey`，其余未知键继续保留
- gateway 配置 schema 由 `contracts/config.json` 导出，宿主 `GatewayConfigSchema.swift` 与 `GatewayConfigWriter` 写前校验未知叶子路径；`runtime.selfManaged` 与 `legacySearch()` 双轨已移除，统一经 `agent-gateway.yaml` 与生成契约读写；配置文件名与环境变量名由生成常量 `GatewayConfigSchema.configFile` / `configEnv` 提供，代码统一走 `GatewayConfigWriter.fileName` / `fileURL(in:)` / `archivePath`

## 设置窗口（Settings）

- 设置窗口左侧分类覆盖 `default-config.yaml` 全部叶子键；路径清单在 `Sources/App/SettingsCatalog.swift`，新增或修改配置键必须在同一次改动内同步默认模板、`ConfigTypes` 模型/解码、清单与表单、中英文 i18n 及文档契约（面向人的配置参考在 `docs/zh/configuration.md` 与 `docs/en/configuration.md`），否则 `SettingsModelTests` 的覆盖断言与 `utility settings-check --coverage` 失败，规则见 `.claude/rules/config-settings-sync.md`
- `search.runtime`（`timeoutSeconds` / `parallel` / `concurrency`）与 `search.engines.adFilters` 由 `SearchConfig` 模型承接并随 `agent-gateway.yaml` 写入；`read.minChars` 由 `ReadConfig` 承接写入；`GatewayConfigWriter` 写前按 `config.json` schema 校验叶子路径，并保留 YAML 中已存在的网关未知子键
- `mcp.backupRetentionDays`（默认 5）写入 `agent-gateway.yaml` 的 `memory.backup.retentionDays`，控制程序创建的数据库快照备份每日清理的保留天数（`0` = 下一次清理全部移走）；设置表单放在「通用」页与 `general.logBackupCount` 相邻
- `modelProxy.pricing` 配置每上游提供方与模型的计价公式（`provider`、`model`、`formula`）与全局单字符币种符号（`currencySymbol`，默认 `¥`）；宿主校验符号恰为一个 Unicode 标量、提供方与模型非空且组合不重复、公式非空，gateway `core.config.proxy_pricing` 为唯一读取入口（默认值集中 `PROXY_PRICING_DEFAULTS`），公式语法与未计价行为见 `services/usage/pricing.py`
- 可选段 `mcp` / `modelProxy` 缺失或解码失败时为 `nil`：设置界面按默认值展示，绑定（`mcpBinding` / `proxyBinding`）仅在用户修改该段字段时才物化，未编辑的 `nil` 段由 `ConfigManager.apply` 的顶层未知键合并保留，避免覆盖原文件
- `SettingsModel.save()` 先 `clean()` 清理 `ai.model` 与各字符串数组的空项/纯空白项（模型名与 provider `aliases` 键值去首尾空白，空别名丢弃，重复归一化别名在清理前报错），再 `validate()`；校验覆盖端口（0–65535）、数值范围、热键合法性、RSS 源/提供方必填、任务名唯一与必填命令、规则命令必填等；`must match known catalog` 的字段一律保存前阻断：`rss.daily.quality.profile`（gateway `quality.profiles` + `default`）、`mcp.toolDefaults`（内置工具与参数）、翻译语言（首/次语言禁 `auto`）、`mcp.brain.pairMode`、`rss.daily.quality.onError`；失败不写盘
- 保存沿用 `ConfigManager.apply`：整份 YAML 编码、保留未知顶层键、`config.yaml.bak` 备份、重载并写 `agent-gateway.yaml`；`search` 段随配置模型一起编码
- 列表/映射编辑器：`SettingsStringList`（占位符不占左列）、`SettingsAppList`（排除应用通过 `NSOpenPanel` 选择 `.app`）、`SettingsBuiltinLanguageList`（项目图内置语言固定展示、不可删除；全选对应空列表）、`SettingsToolDefaultsEditor`（工具/参数联动下拉）、`SettingsMapEditor`（`synonyms`、provider `aliases`）；对象数组（RSS 源、提供方、输出规则、安全分类器适配器及其客户端匹配、定时任务）为卡片编辑
- 提示词模板页 `PromptsSettingsView` 与 `PromptDraftStore` 读写 `~/.config/utility/prompts/<feature>.md`（不存 `config.yaml`），按 `PromptCatalog` 分组、校验占位符与 JSON 输出键；旧 `translation.prompt` 与 `prompts.templates` 已移除，不提供兼容读取
- 安全分类器页 `ClassifierSettingsView` 根页保留 `classifierModel` 与「更多设置」入口；适配器子页编辑 `modelProxy.classifierAdapters`（内置项带标记、可启停不可删除，自定义项可新增/编辑/删除，校验唯一 id、标签格式、阈值范围与类别正则）；规则子页由 `ClassifierRuleStore` 读写 `~/.config/utility/classifier/` 下的 YAML 通用规则文件（不存 `config.yaml`，目录按需创建，不存在时使用内置规则）：校验时把当前草稿写入临时 staging 目录并调用 `agent-gateway classifier validate --user-dir <staging>`，保存时写入规则目录并把删除文件移入废纸篓；修改后由网关热加载
- 文案只在 `Sources/Resources/<lang>.json` 的 `settings.*` 命名空间，改后 `python3 scripts/gen-l10n.py`
- 设置窗口 `SettingsView` 侧栏保持 15 个分类，长页面通过 `SettingsSubpage`（`SettingsSubpage.swift`）在分类根页内进入二级子页，子页壳 `SettingsSubpageScaffold` 提供返回与面包屑，根页用 `SettingsNavigationRow` 列出「更多设置」：模型代理根页保留基础代理项，子页为上游 AI 服务/费用计价/输出过滤/客户端文本；安全分类器根页保留分类模型，子页为适配器/规则；MCP 根页保留服务与笔记索引，子页为嵌入与检索/记忆与神经元/大脑与摘要/同义词与工具默认；RSS 根页保留日报基础项，子页为抓取与摘要/质量过滤/订阅源；提示词模板根页按 `PromptCatalog` 分组列出，点击进入该组编辑子页
- 隔离验证：`utility settings-check --coverage --roundtrip --render <dir>` 配合 `scripts/e2e-settings.sh`（临时 `HOME` + `CFFIXED_USER_HOME`，不触碰生产配置）；`--roundtrip` 会校验当前 HOME 与系统账户 HOME 不同，否则拒绝执行；`--render` 离屏渲染各分类及 `SettingsSubpage.renderable` 子页 PNG

## 类型边界（ConfigValue）

- `GatewayConfigWriter`、`ConfigManager` 与跨语言 JSON/YAML 解析统一走 `ConfigValue`（`Sources/Core/ConfigValue.swift`）：`null/bool/int/double/string/array/object` 值树提供 `loadYAML`、`yamlString(sortedKeys:)`、`jsonData(pretty:sortedKeys:)`、`fromEncodable`、`merging(_:dynamicMapPaths:path:)` 与 `leafPaths(prefix:)`；未知键保留与 `mcp.synonyms`/`mcp.toolDefaults` 整块替换语义由 `merging` 实现
- `ConfigManager.mergeUnknownKeys(_ updated: ConfigValue, original: ConfigValue, path:)` 与 `mergedWithTemplate(_ original: ConfigValue, _ template: ConfigValue, path:)` 取代 `[String: Any]` 字典合并；`SettingsCatalog.bundledTemplate()` 返回 `ConfigValue?`
- 生产源码与测试同口径禁止 `[String: Any]`、`as? [String: Any]` 与 `JSONSerialization`；门禁 `python3 scripts/check-dynamic-access.py` 扫描 `Sources/**/*.swift` 与 `Tests/**/*.swift`，白名单 `scripts/dynamic-access-allowlist.txt` 只减不增（生成契约文件豁免），已接入 `scripts/run-tests.sh`

## 项目配置与多租户（阶段 3）

- `<project_root>/.agent-gateway/config.json` 只接受 v2（`version: 2` + `graph.*`），并读取 `project`（id/name）、`ownership`（tenant/organization/department/owner）与 `memory`（scope/retrievalMode）；缺少或不合法的 v2 版本按无配置回退默认；`ScannerConfig` 的 `projectSummary` 展示脱敏归属，忽略与 tenant 同名的 organization，展示字段经控制字符/空白收敛、64 字符截断并丢弃邮箱与疑似密钥值。
- `memory.scope` 按 `^[A-Za-z0-9][A-Za-z0-9._:-]{0,191}$` 校验，非法值使项目配置整体回退默认；`retrievalMode` 仅接受 `personal`/`authorized`/`global`，其他回退 `personal`；非字符串数组项被忽略而非使整份配置失效。
- 项目声明配置固定 `<project_root>/.agent-gateway/config.json`；gateway 项目状态（`graph.sqlite`/锁/日志/索引标记）默认位于 `<tenant_root>/projects/<sha256(realpath(project_root))[:16]>/`，`GATEWAY_PROJECT_DIR`/`graph.stateDir` 仅允许相对路径并解析到租户 root 内（绝对或越界拒绝 `project_path_denied`）；命名租户需匹配 `ownership.tenant`；旧项目内 `.agent-gateway/graph.sqlite` 不迁移。
- include/exclude 采用 gitignore 风格 glob：无 `/` 的模式匹配任意深度，尾 `/` 等价 `**`，支持 `!` 取反（后匹配者优先）、`[...]` 字符类与 `\` 转义。
- `ProviderConfig.aliases`（别名 → 真实模型名）写入 proxy provider 的 `aliases` 字段；目标模型必须在该 provider `models` 内，别名不跨 provider 重复；别名优先于模型名匹配（可与某个 `models` 条目同名），设置页保存前校验并清理空白项（含 provider `name` 与 pricing 的 `provider`/`model`/`formula`）。
- gateway 契约 `contracts/*.json` 变更后逐字节同步到 `Sources/Gateway/` 并重跑 `gen-contracts.py`、`gen-contracts.py --check`、`check-contracts.py`；JWT `writable_scope_ids`/错误码 `scope_forbidden`/`rate_limited`/JWKS 配置键/`schema v14` 均已进入契约。
- 桌面宿主固定本地单租户 `local`（`tenantEnvironment()` 只注入 `GATEWAY_TENANT_ID=local`/root/user，不注入 `GATEWAY_TENANTS`；任务子进程启动环境同样剥离 `GATEWAY_TENANTS`）；多租户成员、JWT、supervisor 与项目租户配置只部署在独立 gateway。
