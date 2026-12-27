# 模型计价与按天费用任务清单

总纲与设计见 [plan.md](plan.md)。仓库路径约定：命令中的 `../agent-gateway` 与相对路径以 utility 仓根为工作目录；`src/...`、`tests/...` 指 `../agent-gateway`，`Sources/...`、`docs/...` 指 utility 仓。所有测试使用合成模型名、合成 token 数与隔离 HOME/租户目录，不使用生产配置与真实数据。

## 阶段 0：准备与事实核对

- [x] T0 核对现有配置契约、MCP 工具注册、用量表迁移与注记剥离测试位置，记录实现前基线（依赖：无，规模：S）

### T0 基线与实现前核对

**动作**

- 读取 `../agent-gateway/src/agent_gateway/services/proxy/{usage_db,usage_record,proxy_state,proxy_response_note,proxy_rewrite}.py`、`services/protocol/{tool_schema,tool_registration}.py`、`services/edge/routes.py`、`core/config_schema.py`、`contracts/config.json`；
- 读取 `Sources/Core/ConfigTypes.swift`、`Sources/App/SettingsCatalog.swift`、`Sources/App/Settings/SettingsProxyView.swift`、`Sources/Resources/default-config.yaml`；
- 运行基线测试并记录现状失败（若有）。

**验收**：基线命令结果记录到本计划证据目录；无改动。

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t .`（基线）
- 命令：`bash scripts/run-tests.sh`（utility 基线）

**依赖 / 规模**：无 / S

## 阶段 1：配置、上游模型与计价引擎

- [x] T1 gateway 配置 schema、默认值与计价配置访问器（依赖：T0，规模：M）
- [x] T2 `upstream_model` 记录、迁移与别名区分（依赖：T1，规模：M）
- [x] T3 公式求值器与计价引擎（依赖：T1，规模：L）
- [x] T4 按天聚合与作用域过滤（依赖：T2、T3，规模：L）

### T1 gateway 配置与契约

**文件**

- 修改：`agent-gateway/src/agent_gateway/core/config_defaults.py`、`core/config_schema.py`、`core/config.py`（新增 `proxy_pricing` 读取，含 `context` 感知）
- 修改：`agent-gateway/contracts/config.json`（通过 `agent-gateway --export-contracts --contracts-out contracts` 重新导出并逐字节同步）
- 更新：`agent-gateway/docs/zh/configuration.md`、`docs/en/configuration.md`；utility 对应配置参考在 T7 一起同步

**接口**

- 配置段 `server.proxy.pricing`：`currencySymbol`（默认 `¥`，必须恰好 1 个 Unicode 标量）、`models`（`[{model, formula}]`，默认空）。
- `core.config.proxy_pricing(context)` 返回解析后的只读结构；非法符号/重复模型/空公式返回空计价配置并记录明确 warning（不静默 0 元）。
- 不新增环境变量覆盖键；配置读取遵守 `core.config` 唯一入口与默认值集中约束。

**验收**

- 配置 schema 校验通过；默认值生效；非法币种符号被拒绝并告警；重复模型取首条并告警；上下文隔离读取互不串。
- 契约导出后 `--check-contracts`、`--check-config-schema` 退出 0。

**验证**

- 命令：`cd ../agent-gateway && agent-gateway --export-contracts --contracts-out contracts && agent-gateway --check-contracts && agent-gateway --check-config-schema`
- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_config_schema tests.test_config_reload_guard -v`

**依赖 / 规模**：T0 / M

### T2 `upstream_model` 记录与迁移

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/proxy/proxy_state.py`（保存解析后实际发给上游的模型）、`proxy_rewrite.py`（记录调用传入）、`usage_record.py`、`usage_db.py`
- 修改：`agent-gateway/src/agent_gateway/core/observability.py` 若 api_usage 导出字段需要登记；相关契约重新导出
- 新建测试：`agent-gateway/tests/test_proxy_upstream_model.py`（或现有 proxy 测试内新增）

**接口**

- `_ProxyState.upstream_model`：取别名解析/分类器覆盖后 `request_body["model"]`，`record_usage` 写入 `api_usage.upstream_model`。
- 旧库启动迁移：`ALTER TABLE api_usage ADD COLUMN upstream_model TEXT`；回填规则：`route_detail` 的 `upstream=` 值优先，否则 `model`；增加时间+模型查询所需索引；迁移幂等。
- 聚合与计价查询统一使用 `upstream_model`，空值回退 `model`；`requested_model` 保留为客户端请求名，不用于计价分组。

**验收**

- 别名 `alias-x` 命中上游 `up-upstream-a`、别名/直连命中 `up-upstream-b` 时，两条记录 `upstream_model` 分别正确，`requested_model` 保持原值；分类器 profile 覆盖模型后与实际发送一致。
- 旧库迁移不丢行、不覆盖已有非空值、重复启动幂等；旧行回填结果符合规则。
- 响应缺 `model`（尤其非流式）时计费仍可按 `upstream_model` 归属。

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_proxy_upstream_model tests.test_usage_db -v`

**依赖 / 规模**：T1 / M

### T3 公式求值器与计价引擎

**文件**

- 新建：`agent-gateway/src/agent_gateway/services/proxy/proxy_pricing.py`（纯逻辑，不依赖 web）
- 新建测试：`agent-gateway/tests/test_proxy_pricing.py`

**接口**

- `compile_formula(text) -> CompiledFormula | FormulaError`：Python AST 白名单（算术、比较、布尔、条件表达式、常量、白名单变量/函数），拒绝属性、下标、赋值、循环、导入、推导式；变量集合固定为 `input_tokens`/`output_tokens`/`cache_read_tokens`/`cache_write_tokens`，函数 `min`/`max`/`abs`/`round`/`floor`/`ceil`/`hour_in`/`weekday_in`；编译结果缓存。
- `evaluate_row(formula, row, pricing_timezone=None) -> Decimal`：所有数值用 Decimal；时间辅助按行 UTC 时间戳换算指定 IANA 时区（`zoneinfo`）；除零、未知变量、语法错误、负数结果抛/返回明确错误；返回两位小数格式化 helper `format_amount(Decimal) -> str`（`ROUND_HALF_UP`，固定两位）。
- `PricingConfig`：`currency_symbol`、以 `upstream_model` 精确匹配的规则表、配置指纹；提供 `rule_for(model)`，未匹配返回 None。
- 公式异常记录结构化 warning（不含用户数据），不影响其他模型/请求。

**验收**

- 常见公式（输入/输出、缓存读、缓存写、上下文分档、分时时段）计算正确；`Decimal` 精度与 `0.005 → 0.01` 舍入样例通过；非法公式、未知变量、除零、负结果不崩溃并标记未计价；沙箱拒绝 `__import__`、属性访问、下标与赋值。

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_proxy_pricing -v`

**依赖 / 规模**：T1 / L

### T4 按天聚合与作用域过滤

**文件**

- 新建：`agent-gateway/src/agent_gateway/services/proxy/usage_cost.py`
- 修改：`agent-gateway/src/agent_gateway/services/proxy/proxy_models.py`（复用同一作用域过滤 helper，避免两套 SQL 语义）
- 新建测试：`agent-gateway/tests/test_usage_cost.py`

**接口**

- `day_bounds_utc(date_str, tz_name) -> (start_utc_iso, end_utc_iso)`：`zoneinfo.ZoneInfo`，缺省时区取系统当前时区（`datetime.now().astimezone()` 对应 IANA 名；无法解析时按系统本地固定偏移，文档说明）；非法日期/时区抛明确错误。
- `usage_cost_for_day(context, date_str, tz_name=None, principal=None, scope_filter=None) -> DayCost`：查询 `[start, end)` 范围并按 `upstream_model` 分组，汇总四项 token 与请求数；逐行求公式后求和并最终化为两位小数；返回模型列表（含 `priced`/`cost`）与 totals、`unpriced` 计数；缺库/零行返回空结构；复用 `_usage_scope_sql` 权限规则（local 不筛；JWT 按可读 scope）。
- `today_model_cost(context, upstream_model, ...)`：复用同一逻辑供尾注查询；支持 per-(tenant/root, 本地日期, 时区, 模型, 配置指纹) 短期缓存与 `record_usage` 后失效。

**验收**

- 合成行跨 UTC 午夜时在 `Asia/Shanghai`、`America/Los_Angeles`、`UTC` 下归属正确；DST 切换日边界正确；非法日期/时区返回错误。
- 同一别名路由到两个上游模型时分组与费用分别计算；`unpriced` 模型 `cost=null`；权限过滤下不同用户/租户数据不串。
- 聚合费用按精确值求和后两位小数，不因逐行舍入产生偏差。

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_usage_cost -v`

**依赖 / 规模**：T2、T3 / L

## 阶段 2：对外出口（MCP 与响应尾注）

- [x] T5 MCP 工具 `usage_cost`（依赖：T4，规模：M）
- [x] T6 响应尾注追加当天费用与剥离（依赖：T4，规模：M）

### T5 MCP 工具 `usage_cost`

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/protocol/tool_schema.py`、`tool_registration.py`、`services/edge/routes.py`（`LOCAL_TOOLS` 与 handler）
- 修改：`agent-gateway/contracts/tools.json`（重新导出）及工具文档
- 新建测试：`agent-gateway/tests/test_usage_cost_tool.py`（或既有 edge/mcp 工具测试扩展）

**接口**

- 工具 `usage_cost`，参数 `date?: string`（`YYYY-MM-DD`，缺省所选时区今天，作为截止日期）、`timezone?: string`（IANA 名，缺省系统当前时区）、`days?: integer`（非负整数，缺省 `0`；`0` 即所选日期当天，`N` 从所选日期往前数 `N` 天到所选日期，含首尾）；参数校验失败返回 `{"error": ...}` 文本而非异常。
- 返回 JSON：`days`、`date`、`startDate`、`endDate`、`timezone`、`currencySymbol`、`totals`（`cost` 两位小数字符串；`requests`、`input_tokens`、`output_tokens`、`cache_read_tokens`、`cache_write_tokens`；未计价请求/模型标识）与 `models`（按 `upstream_model` 分组，`priced`、`cost`、用量）；无计价规则 `cost: null`; 缺库/空数据返回零用量结构。
- 通过当前请求租户/principal/scope filter，读取该租户 `token_usage.sqlite` 只读连接；不跨租户。

**验收**

- MCP 工具列表含 `usage_cost`；缺省参数与显式 `date`/`timezone`/`days` 行为符合 T4 边界测试；输出两位小数；`priced=false` 不被计入已计价合计；权限上下文生效。

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_usage_cost_tool -v`

**依赖 / 规模**：T4 / M

### T6 响应尾注当天费用

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/proxy/proxy_response_note.py`、`proxy_rewrite.py`、`locales/zh-Hans.json`、`locales/en.json`
- 新建测试：`agent-gateway/tests/test_proxy_response_note_cost.py`（并更新既有注记/剥离测试）

**接口**

- `build_note` / `SSENoteInjector` / `NoteBodyBuffer` 接收当前上游模型与当天费用段（或可延迟查询的 provider），文案键 `proxy.note.cost`：中文 `{model} - 已使用 {cost}{symbol}`，英文对应；费用直接附在首段模型名后，不再在行尾重复模型。
- 费用查询使用 T4 当前租户/权限/系统本地时区当天已落库用量；当前请求尚未落库时不计入；无规则或无用量省略该段。
- `is_note_line` 与 `NOTE_APPLIED_PREFIXES`/`NOTE_EMPTY_EXACT` 同步派生费用段识别（覆盖中英文所有模板），兼容无费用段的旧注记；结构化 JSON、工具调用轮、`/raw`、分类器继续不追加。
- 注记显示的模型与计价查询键统一使用上游真实模型（`state.upstream_model`），alias 不改变归属。

**验收**

- 单元与流式测试断言最终注记形如 `deepseek-flash - 已使用 33.51¥ | 上下文 ... | 已执行: ...`（或空改写下的对应形态）；两位小数；无计价/无用量时不追加；别名命中不同上游分别取各自当天费用；请求侧剥离带费用段的 assistant 回声且不误删普通文本；SSE/JSON 双路径覆盖。

**验证**

- 命令：`cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_proxy_response_note tests.test_proxy_response_note_cost -v`

**依赖 / 规模**：T4 / M

## 阶段 3：宿主 UI、文档与收口

- [x] T7 utility 配置模型、默认模板、设置界面与 i18n 同步（依赖：T1，规模：M）
- [x] T8 独立计价文档与主流模型公式（依赖：设计定稿，可与 T7 并行，规模：L）
- [x] T9 双仓文档/架构/契约全量同步与验证收口（依赖：T5、T6、T7、T8，规模：M）

### T7 utility 设置与 UI 同步

**文件**

- 修改：`Sources/Resources/default-config.yaml`、`Sources/Core/ConfigTypes.swift`、`Sources/App/SettingsCatalog.swift`、`Sources/App/Settings/SettingsProxyView.swift`
- 修改：`Sources/Resources/zh-Hans.json`、`Sources/Resources/en.json`（运行 `python3 scripts/gen-l10n.py`）
- 同步：`Sources/Gateway/config.json`、`Sources/Core/GatewayConfigSchema.swift`（由 gateway 契约副本生成）
- 修改/新建测试：`Tests/...` 设置模型覆盖/校验测试、`scripts/e2e-settings.sh` 相关断言

**接口**

- `ModelPricingConfig`/`ModelPriceRule` Codable，字段 `currencySymbol`（单字符 `Character` 校验）、`models`（`model`、`formula`）；设置保存前校验币种符号恰为 1 个 Unicode 标量、模型非空且不重复、公式非空；保存沿用清理与未知键保留逻辑。
- 设置页「模型代理」增加「费用计价」区域，字段支持清除/禁用/只读既有规范（UIX-05），错误提示中英文完整。

**验收**

- `SettingsCatalog` 覆盖新叶子路径；保存/重载 roundtrip 后 `config.yaml` 与 `agent-gateway.yaml` 中值保持；非法符号（空/两字符）与重复模型/空公式被阻断；`utility settings-check --coverage --roundtrip --render` 与 `bash scripts/e2e-settings.sh` 通过。

**验证**

- 命令：`bash scripts/run-tests.sh`
- 命令：`bash scripts/e2e-settings.sh`

**依赖 / 规模**：T1 / M

### T8 独立计价文档与主流模型公式

**文件**

- 新建：`docs/zh/guides/model-pricing.md`、`docs/en/guides/model-pricing.md`
- 修改：`docs/zh/guides/model-proxy.md`、`docs/en/guides/model-proxy.md`、`docs/zh/configuration.md`、`docs/en/configuration.md`、README/指南索引
- 修改：`../agent-gateway/docs/zh/configuration.md`、`docs/en/configuration.md`、`docs/zh/guides/token-proxy.md`、`docs/en/guides/token-proxy.md`、`docs/zh/guides/mcp.md`、`docs/en/guides/mcp.md`

**内容要求**

- 配置键/UI 位置/单字符币种/两位小数与舍入/别名按上游模型区分；
- 公式语法、变量、函数、时间辅助、未计价行为；
- `usage_cost` 工具参数、默认时区/日期、返回字段示例；
- 响应尾注格式、当前轮到未计入的说明、跳过条件；
- **所有主流模型计费公式**：OpenAI GPT、Anthropic Claude、Google Gemini、DeepSeek、阿里通义千问、字节豆包、月之暗面 Kimi、智谱 GLM、MiniMax，覆盖输入/输出、缓存读/写、上下文长度分档、批量/优先级倍率、分时时段等公式模板，并注明非请求费用（缓存存储按 token·小时、搜索按次）与法定节假日等未覆盖项。

**验收**

- 中英文页面标题/链接结构对应；`python3 scripts/check-docs.py`、`python3 scripts/check-doc-contracts.py`、gateway `scripts/check_docs.py` 通过；文档中公式示例可直接复制为配置并通过公式编译测试（补一条文档示例测试或脚本校验）。

**依赖 / 规模**：设计定稿 / L

### T9 双仓收口与验证

**动作**

- 更新 utility `.claude/docs/architecture/{token-proxy,mcp-server,config}.md`（及新增计价模块说明）与 gateway 相关架构/开发文档；
- 运行双仓全部验证命令，记录退出码与证据级别；在 `.agent/plans/2026-12-27-model-pricing-cost/evidence/` 保存隔离测试输出摘要；
- 完成独立 Review 清单与未决项，更新 `.agent/status.md` 与任务勾选；未获用户授权不提交/推送。

**验收**

- gateway：全量 unittest、ruff format/check、mypy、`check_docs.py`、`check_overfitting.py`、`--check-contracts`、`--check-config-schema` 全部退出 0。
- utility：`swift build`、`bash scripts/run-tests.sh`、`python3 scripts/check-docs.py`、`python3 scripts/check-doc-contracts.py`、`python3 scripts/check-overfitting.py`、`python3 scripts/gen-l10n.py --check`、`python3 scripts/check-l10n-contract.py`、`bash scripts/e2e-settings.sh` 全部退出 0。
- 计划验收 1-6 项逐条有测试/L3 证据；未触碰生产数据/配置/凭据。

**验证**

- 命令：见上列命令与 [plan.md](plan.md) 验证部分。

**依赖 / 规模**：T5、T6、T7、T8 / M
