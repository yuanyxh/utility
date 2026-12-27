# 模型计价与按天费用统计计划

状态：completed（实现、Review 修复、验证与本机生产模型配置已完成；未部署/重启服务）
更新：2026-12-27
涉及仓库：`utility`（Swift 宿主、设置界面、文档、契约副本）与 `../agent-gateway`（Python 代理、MCP、配置 schema、契约源）

## 目标

为 token-proxy 增加**用户可配置、按上游模型设置、可扩展**的费用计算能力，并把它接入三处可见出口：

1. `modelProxy.pricing` 配置：按上游模型填写计价公式，全局币种符号限制为单个字符，默认模板、解码、设置界面、i18n 与文档同步；
2. 新增 MCP 工具 `usage_cost`：按天/回溯区间查看用量与计算费用，`date` 默认今天，`timezone` 默认系统当前时区且可传，`days` 往前回溯天数（`0` 即当天，默认 `0`）；
3. 响应尾注追加当前模型当天已计算费用，形态如 `deepseek-flash - 已使用 33.51¥`；
4. 别名路由按别名实际命中的上游模型区分用量、费用与展示；
5. 费用统一用 Decimal 计算，输出保留两位小数（half-up）；
6. 文档单独开篇（`model-pricing` 指南，中英文同步），并默认给出所有主流模型的计费计算公式。

计划阶段只产出本计划与任务清单，不修改代码、配置、契约或生产数据。

## 代码事实依据

- 用量库为每个租户根目录下的 `token_usage.sqlite`，表 `api_usage` 已有 `input_tokens`、`output_tokens`、`cache_read_tokens`、`cache_write_tokens`、`model`、`requested_model`、`route_tier`、`route_detail`、`timestamp` 等列（`agent_gateway/services/proxy/usage_db.py`、`usage_record.py`）。
- 路由阶段 `proxy_state.py` 把 `request_body["model"]` 改写为上游真实模型，`requested_model` 保留客户端请求值；当前 `api_usage.model` 取自上游响应体，响应缺模型时在流式路径回退到改写后的请求模型，非流式路径可能为 `unknown`。别名命中不同上游时缺少一个明确、统一的计费键。
- 响应尾注由 `proxy_response_note.py` 生成：`SEG_JOIN = " | "`，示例 `{model} | 上下文 {N} | 已执行: ...`；文案在 `src/agent_gateway/locales/{zh-Hans,en}.json` 的 `proxy.note.*`；请求侧剥离依赖 `is_note_line` 与 `NOTE_APPLIED_PREFIXES`/`NOTE_EMPTY_EXACT` 从全语言模板派生，新增尾缀必须同步派生逻辑，否则模型复述的注记无法剥离。
- 代理配置链路：`config.yaml modelProxy.*` → 宿主 `GatewayConfigWriter` 写入 `agent-gateway.yaml server.proxy.*`；gateway `contracts/config.json` 导出配置 schema，宿主同步 `Sources/Gateway/config.json` 并生成 `Sources/Core/GatewayConfigSchema.swift`；配置键必须同次同步默认模板、`ConfigTypes`、`SettingsCatalog`、`SettingsProxyView`、i18n 与中英文档（`.agent/rules/config-settings-sync.md`）。
- MCP 工具定义在 `services/protocol/tool_schema.py`（描述、参数 schema）与 `tool_registration.py`（注册），edge 本地工具清单 `LOCAL_TOOLS` 在 `services/edge/routes.py`；工具返回通过 `TextContent` 输出 JSON 文本。
- 现有 `/usage/summary` 以 UTC 当天统计，仅统计 token 与请求，不满足本地时区按天与费用需求。
- 现有文档（`docs/zh/guides/model-proxy.md`、`docs/en/guides/model-proxy.md`）写明“行内费用估算已移除；`/usage` 只统计 token 与请求”，本功能落地后必须更新。

## 架构决定

### 1. 配置模型（高度可扩展）

新配置段：

```yaml
modelProxy:
  pricing:
    currencySymbol: "¥"        # 全局币种符号，必须恰好 1 个 Unicode 标量（单字符）
    models:                    # 每个上游真实模型一条规则
      - model: "deepseek-v4.1-flash-1214"
        formula: "(max(input_tokens - cache_read_tokens, 0) * 0.30 + cache_read_tokens * 0.006 + output_tokens * 1.20) / 1000000"
```

- 对应 gateway 配置键 `server.proxy.pricing.currencySymbol`、`server.proxy.pricing.models`（每项 `model`、`formula`）；不新增环境变量覆盖，宿主写入 YAML，gateway `core.config` 统一读取。
- `currencySymbol` 是全局单字符（默认 `¥`），不按模型拆分，保证跨模型日汇总语义一致；Swift 用 Unicode 标量计数校验，gateway 用 `len(symbol) == 1` 校验，非法值在 UI 保存时阻断，在 gateway 侧记录配置告警并停用计价配置（不得静默按 0 元计算）。
- `models` 以**别名解析后的上游真实模型**为键，精确匹配；重复模型名在 UI 阻断保存，gateway 侧记录告警并取首条；空公式视为无效规则并告警。
- 公式为纯表达式，不执行任意代码。使用 Python AST 白名单求值（`Expression`、算术/比较/布尔/条件表达式 `a if cond else b`、常量、白名单函数与变量），禁止属性访问、下标、赋值、循环、推导式、导入与任何 IO。
- 每行 `api_usage` 计算一次费用，变量（全部 Decimal/整数/时间辅助）：
  - `input_tokens`、`output_tokens`、`cache_read_tokens`、`cache_write_tokens`
  - 辅助函数：`min`、`max`、`abs`、`round`、`floor`、`ceil`
  - 时间辅助函数：`hour_in("Asia/Shanghai")`、`weekday_in("Asia/Shanghai")`（0=周一，基于该行 `timestamp` 的时区换算），用于分时计价
- 公式求值异常、变量未知、除零或结果为负数时：该模型/该行记入 `unpriced` 并记 warning，不使代理或 MCP 崩溃；不得把未配置/计算失败当作 0 元。
- 计算公式以 `Decimal` 运算，仅在最外层展示/汇总时按 `ROUND_HALF_UP` 保留两位小数；不得用二进制浮点。

### 2. 上游真实模型记录（别名区分）

- 新增 `api_usage.upstream_model` 列：在 `_ProxyState` 保存别名解析/分类器覆盖后实际发给上游的 `request_body["model"]`，`record_usage` 写入该列（同时保留 `requested_model` 记录客户端请求名、`model` 记录响应模型）。
- 启动迁移：旧库自动 `ALTER TABLE api_usage ADD COLUMN upstream_model TEXT`；旧行回填规则：`route_detail` 含 `upstream=` 取该值，否则取现有 `model`（`unknown`/空保持空）；新增索引支持按时间范围与模型查询。
- 计价、按天聚合、响应尾注统一按 `upstream_model` 分组和查询；旧数据缺列/空值时回退 `model`。别名命中不同上游模型时，用量与费用分别归属实际上游模型，不按 `requested_model` 合并。

### 3. 费用聚合与按天查询

- 新增共享聚合模块（`services/proxy/` 下的纯 Python 逻辑，供 token-proxy、响应尾注与 edge MCP 工具复用）：
  - 输入：`tenant context`、`date`（`YYYY-MM-DD`）、时区（IANA 名，缺省系统当前时区）、可选的 `principal/scope_filter`。
  - 时区处理：用 `zoneinfo.ZoneInfo` 把本地日期边界 `[date 00:00, next date 00:00)` 转为 UTC 时间范围查询 `api_usage.timestamp`，按本地日期归属，正确处理跨午夜与 DST；日期格式/时区名非法返回明确错误。
  - 聚合：按 `upstream_model` 分组，汇总 `requests`、四项 token 总量；逐行按公式计算精确 Decimal 费用后求和，最终输出 `round_half_up(sum, 2)` 的两位小数字符串；同时返回 `priced`/`unpriced` 标记与币种符号。
  - 复用现有 `_usage_scope_sql` 的权限语义（local 不筛，JWT 按可读 scope 过滤），避免跨用户泄漏；数据库缺失或无记录返回空结果而非报错。
  - 解析与读取使用只读连接，查询失败记录日志并返回结构化错误。
- 响应尾注需要按同一模型重复查询当天费用：按 `(tenant, 本地日期, 时区, upstream_model, 计价配置指纹)` 做短期缓存，并在 `record_usage` 写入后失效，避免每次响应全表重算。

### 4. MCP 工具 `usage_cost`

- 注册为 edge 本地 MCP 工具（`LOCAL_TOOLS`），工具名 `usage_cost`，描述与参数 schema 进入 `tool_schema.py`/`tool_registration.py`/工具契约导出。
- 参数：
  - `date`（可选，`YYYY-MM-DD`，缺省为所选时区的今天，作为截止日期）；
  - `timezone`（可选，IANA 时区名，缺省为系统当前时区；传入非法值时返回明确错误）；
  - `days`（可选，非负整数，缺省 `0`；`0` 表示只查截止日期当天，`N` 表示从截止日期往前数 `N` 天到截止日期，含首尾）。
- 返回 JSON 文本：`days`、`date`、`startDate`、`endDate`、`timezone`、`currencySymbol`、`totals`（费用、请求数、token 汇总）与 `models` 数组（按 `upstream_model` 分组，包含用量、费用、`priced` 标记）；没有计价规则的模型 `cost: null`、`priced: false`，不伪装成 0 元；汇总费用只加已计价模型并单列未计价请求数/模型。
- 使用当前租户与请求权限上下文，不新增跨租户访问；在 edge 工具分发中处理 `_ctx`，与现有本地工具保持一致。

### 5. 响应尾注追加当天费用

- 在首段模型名后直接追加当天费用（不新增重复模型段），例：`deepseek-flash - 已使用 33.51¥ | 上下文 120K | 已执行: shell 过滤`（中文文案按需求示例 `{model} - 已使用 {cost}{symbol}`；英文对应 `{model} - {cost}{symbol} used today`）。
- 文案进入 gateway 两语言 `locales`（`proxy.note.cost`），空/无改写时仍保留现有逻辑；`model` 取当前上游真实模型（与计价键一致），费用取该模型在**系统当前时区当天**已记录的用量费用；当前正在流式返回、尚未写入 `api_usage` 的这一轮不计入（响应注记注入时上游 usage 尚未落库），在文档中明确说明。
- 无计价规则或当天无已记录用量时不追加费用段，不显示 `0.00` 或错误值；格式固定两位小数，符号放数值后（与示例 `33.51¥` 一致）。
- `is_note_line`/`NOTE_APPLIED_PREFIXES` 同步从全语言模板派生费用段识别，确保模型复述带费用段的注记也能从后续 assistant 消息中剥离；结构化 JSON 回复、工具调用轮、`/raw`、分类器请求继续跳过注记。
- 流式 SSE 与非流式 JSON（`NoteBodyBuffer`）两条路径都支持；OpenAI 协议暂维持现状，不新增覆盖范围除非实现成本已验证。

### 6. UI 设置同步

- `Sources/Resources/default-config.yaml` 增加 `modelProxy.pricing.currencySymbol`（默认 `¥`）与 `modelProxy.pricing.models`（默认空列表及注释）。
- `Sources/Core/ConfigTypes.swift` 增加 `ModelPricingConfig`/`ModelPriceRule` 模型与容错解码，键名严格 camelCase 与 YAML 一致。
- `Sources/App/SettingsCatalog.swift` 登记新叶子路径；`Sources/App/Settings/SettingsProxyView.swift` 增加「费用计价」区域：
  - 币种符号输入框，实时/保存校验恰好 1 个 Unicode 标量；不满足时阻止保存并显示错误；
  - 模型计价规则卡片列表：模型、公式可增删改，校验模型非空、去重、公式非空；保存走既有清理与校验流程。
- `Sources/Resources/zh-Hans.json`、`en.json` 增加设置与错误文案，运行 `python3 scripts/gen-l10n.py`；新增 `Sources/Gateway/config.json` 契约副本与生成的 `GatewayConfigSchema.swift`（由 gateway `--export-contracts` 产出后同步）。
- 测试更新 `SettingsModelTests` 覆盖断言与 `scripts/e2e-settings.sh`（coverage、roundtrip、离屏渲染）。

### 7. 文档（单独开篇）

- 新增 `docs/zh/guides/model-pricing.md` 与 `docs/en/guides/model-pricing.md`，与现有指南同级，从 `docs/zh/guides/model-proxy.md`、`docs/en/guides/model-proxy.md`、README/指南索引及 `docs/zh/configuration.md`、`docs/en/configuration.md` 链接引用。内容面向用户，包括：
  - 配置键与设置界面路径、币种符号单字符限制、两位小数与舍入规则；
  - 公式语法、变量、函数、条件表达式、未计价/错误处理；
  - 别名按上游真实模型区分的说明与示例；
  - MCP `usage_cost` 参数、默认值与返回示例（含 `date`/`timezone`/`days` 与区间字段）；
  - 响应尾注格式与「不含当前进行中请求」的说明；
  - **默认给出所有主流模型的计费计算公式**：按计费结构分类覆盖 OpenAI GPT、Anthropic Claude、Google Gemini、DeepSeek、阿里通义千问（百炼）、字节豆包（火山方舟）、月之暗面 Kimi、智谱 GLM、MiniMax；每个模型族给出可直接改写价格的公式（输入/输出、缓存读/写、上下文长度分档、批量/优先级倍率、分时时段等），并明确标注引擎按请求记录计算、无法从用量记录推导的非请求费用（如按 token·小时缓存存储费、按次搜索费）与法定节假日时段需要另行处理。
- 同步 gateway 文档 `docs/zh/guides/token-proxy.md`/`docs/zh/guides/mcp.md`/`docs/zh/configuration.md` 及英文对应页，补充配置键、MCP 工具、注记行为与上游模型区分；同步 utility `.claude/docs/architecture/token-proxy.md`、`mcp-server.md`、`config.md` 及新增的计价架构说明（不变量：上游键、Decimal、两位小数、未计价不记 0、公式沙箱、作用域过滤）。
- 文档检查按 `python3 scripts/check-docs.py`、`python3 scripts/check-doc-contracts.py`、gateway `scripts/check_docs.py` 执行，中英文结构与链接一一对应。

## 非目标

- 不做多币种/汇率换算，不按模型拆币种符号（全局单字符）。
- 不自动更新官方价格，不内置会被静默当作最新价格的厂商价格表；默认配置 `models` 为空，文档提供各主流模型公式模板供复制配置。
- 不对用量记录缺失的外部费用建模：按 token·小时缓存存储费、按次搜索/工具费、供应商侧订阅/阶梯商务折扣不计入本引擎；法定节假日日历不内建。
- 不重算历史记录并写回历史费用，不迁移删除旧用量数据，不改动生产数据库、配置或进程。
- 不新增服务端/移动端/新数据库依赖；不改动现有非 Anthropic 响应注记覆盖范围（除既有跳过规则外）。
- 不在计划阶段实施代码。

## 验收

1. **配置/UI**：设置页可配单字符币种符号与每个模型公式；非法符号（空、两个字符）保存被阻断；重复模型/空公式被阻断；保存往返后 `config.yaml` 与 `agent-gateway.yaml` 保留值，`--coverage`、`--roundtrip`、`--render` 与 `e2e-settings.sh` 通过。
2. **计价引擎**：给定合成 `api_usage` 行与公式，按公式精确计算并用 `ROUND_HALF_UP` 保留两位小数（如 0.005→0.01）；错误公式/未知变量/负数不崩溃且标记未计价；相同请求别名解析到不同上游模型时按 `upstream_model` 分组、配置互不串用。
3. **MCP `usage_cost`**：工具在 MCP 列表可见；缺省 `date` 为所选时区今天，缺省时区为系统当前时区，`days` 默认 `0`（只查当天）；显式 `date`/`timezone`/`days`（含跨 UTC 午夜与 DST 样例）按本地日期正确归属；返回 `days`/`date`/`startDate`/`endDate`、按模型用量与两位小数费用；无计价模型 `priced=false`/`cost=null`。
4. **响应尾注**：SSE 与非流式最终文本都在首段模型名后追加形如 `deepseek-flash - 已使用 33.51¥` 的当天费用，后续接原有摘要段；两位小数；无价格配置或无当日用量时省略；当前进行中的这一轮不计入；模型复述带费用段的注记在下一轮被剥离；`/raw`、分类器、工具调用轮、结构化 JSON 不追加。
5. **文档**：新增中英文独立计价指南，包含所有主流模型计费公式与限制说明；配置参考、模型代理指南、MCP 工具说明与架构文档同步，文档门禁通过。
6. **验证命令**（全部实跑后记录退出码与证据级别）：
   - gateway：`PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t .`、`ruff format --check src tests scripts`、`ruff check src tests scripts`、`.venv/bin/mypy`、`python scripts/check_docs.py`、`python scripts/check_overfitting.py`、`agent-gateway --check-contracts`、`agent-gateway --check-config-schema`（契约变更先导出并同步宿主副本）。
   - utility：`swift build`、`bash scripts/run-tests.sh`、`python3 scripts/check-docs.py`、`python3 scripts/check-doc-contracts.py`、`python3 scripts/check-overfitting.py`、`python3 scripts/gen-l10n.py --check`、`python3 scripts/check-l10n-contract.py`、`bash scripts/e2e-settings.sh`。
   - 证据：合成租户数据下的 gateway 集成/单元用例与隔离设置 E2E；不使用生产配置、真实凭据或个人数据。

## 任务分解

见 [tasks.md](tasks.md)。
