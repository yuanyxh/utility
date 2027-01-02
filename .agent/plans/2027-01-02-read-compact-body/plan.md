# agent-gateway 硬编码词汇与具体耦合全量清理实施计划

**目标：** 按 `清单文档 `agent-gateway 硬编码词汇与具体耦合清单.md`` 全部处理意见，完成两仓代码、契约、设置界面、文档与门禁的同步清理。

**背景：** 清单列出 38 项内容判据词表、具体产品/域名/模型/端口与评测数据耦合；前 5 项已出单批计划，用户 2027-01-02 指定「全部」，扩展为全清单覆盖。用户当次修正：「不加新的质量控制」「不加！！」「紧凑正文去掉」，因此读判据只按既有 `read.minChars` 丢弃短正文，不新增配置键、开关或清洗逻辑；其余项按各自处理意见执行。

**架构：** 内容词表判据从通用读取层移除，改由长度与协议状态判定；搜索协议与引擎适配分离为 `services/search/adapters/`；分类器与图解析的协议/适配层独立成文件；服务名与端口统一常量并加门禁；评测数据脱敏与门禁补漏单独授权执行。

**技术栈：** Python 3.12、Swift 6 / AppKit、Yams、`ConfigValue`、`git`。

**计划状态：** 待批准

**依据：** 清单；两仓 `AGENTS.md`、`.agent/rules/config-settings-sync.md`、`.claude/docs/architecture/config.md`、`.claude/docs/architecture/contracts.md`；只读核查结果见各任务事实条目。

**改口记录：** 2027-01-02 初版仅覆盖清单第一节 5–9 项；同日用户指定「全部」，扩展为全清单；同日用户修正「紧凑正文去掉」，撤销 `_compact_body` 与正文清洗。同日用户修正「`search.engines.baidu.adFilters` 是特化，改为 `search.engines.adFilters` 通用过滤域名规则」，广告过滤在协议层对所有引擎统一生效。目录名沿用 `2027-01-02-read-compact-body`，以本文件正文为准。

## 清单定位校正

只读核查发现清单 5 处定位偏差，执行时以本节为准：

| 清单写法 | 实际事实 |
|---|---|
| `core/config_defaults.py:17-32` 为引擎端点 | 17-32 是 `pipeline.rerankRescue.stopwords`（14 词，非 15）；引擎端点在 `115-188` |
| `engines.py:474` `s-data` 属搜狗 | `_BAIDU_SDATA_RE` 属百度新版卡片摘要；搜狗解析是 `_parse_sogou`（403-471） |
| `web_search.py:60` Baidu 特化分支 | 无分支，仅 `reset_http_state` 注释提及 Baidu warm-up；特化全在 `engines.py` |
| utility 侧 `contracts/config.json` | 实际是 `Sources/Gateway/config.json`，与 gateway `contracts/config.json` 逐字节同步 |
| 7 家引擎端点含 google | 7 个内置 HTTP 引擎为 bing/duckduckgo/brave/sogou/so360/baidu/marginalia；google 仅靠 `search.providers` 外部命令注入 |

## 非目标

- 不新增配置键、开关、阈值、评分、密度、语言判据或正文清洗（`read.minChars` 沿用现有 200；用户明确要求「不加新的质量控制」「不加！！」「紧凑正文去掉」）。
- 不引入第三方正文质量检测或抽取库；保留 `trafilatura` 与 `html_to_markdown`。
- 清单标「保留」的 11 项不改动：`_BOILERPLATE_RE`（扩展更多属增强）、`SHELL_TOOLS_DEFAULT`、`skip_headers`、`classifier/adapters.py`、`protocols/mapping.py`、`protocols/responses.py`、`storage/wiki.py`、`storage/provenance.py`、UA 池、脚本端口 9001/9011、`check_overfitting.py` 主体结构（仅补忽略目录扫描能力）。
- `core/models.py` 嵌入模型与 `Qdrant/bm25` 经核查均在用，按「保留默认，未用到则移除」保留：前者全部常量有调用方且绑定生产冷集合名 `knowledge_base_jinazh768`；后者是 Qdrant 官方稀疏字段名，与 mem0 集合 schema 及 `contracts/memory.json:737` 绑定，企业共享 Qdrant 同用该 slot。
- 不改协议错误码常量与 `contracts/{api,tools,conventions}.json` 的错误码枚举（除 `demo-mcp` 服务名与 `use_proxy` 参数移除引起的契约变更）。
- 提交、推送、合并、删除与改写历史均需用户明确授权；所有删除改为移入废纸篓。

## 全局约束

- 事实优先：改前核对代码、测试与契约；不确定的先查证，禁止猜测修改。
- 配置键变更同一次改动同步默认模板、模型/解码、设置界面与 i18n、双语文档与契约；`e2e-settings.sh` 校验模板叶子键与 schema 完全一致。
- 两仓契约逐字节一致；`GatewayConfigSchema.swift`、`GatewayRuntimeContract.swift`、`GatewayToolCatalog.swift`、`GatewayMemoryContract.swift` 由生成器产出，禁止手改。
- 生产与用户配置改动前先备份；不触碰生产数据库与运行实例，除非用户明确授权。
- 禁止新增 `[String: Any]`、`as? [String: Any]` 与 `JSONSerialization`；禁止大段一次性注释；文件操作一律绝对路径。
- 完成前实跑验证命令并给出退出码与证据级别。

## 复杂度追踪

无。

## 假设

- 字数门槛 x 复用既有 `read.minChars`（默认 200，与 `RSSBodyBudget.minBodyChars` 一致）；正文保持 `extract_article` 原样 Markdown。
- 搜索适配层分离以「协议/级联留在 `engines.py`，引擎解析、引擎页判定、外站 API、跳转解析迁入 `services/search/adapters/`」为边界；现有 `_PARSERS` 静态字典升级为注册 API，门面 `web_search.py` 保持兼容转发。
- 广告过滤配置键为 `search.engines.adFilters`（通用域名/正则过滤规则列表，不绑定具体引擎），对所有引擎解析结果统一生效；默认规则包含现有 4 条百度广告域名模式，接入 `search.engines` 既有配置树与 utility 设置界面。
- 记忆迁移词表与 `facts.py` 槽位兼容移除会改变旧库修复和冲突判定语义；执行前须在生产库只读副本上验证，并先备份。
- 若上述假设有误，在批准前指出，停止落设计。

## 取舍

| 决策 | 代价 | 什么证据会让我改主意 |
|---|---|---|
| 读判据只按 `read.minChars`，不做紧凑化 | 登录/导航残片计入字数，短页可能误判 `ok`；shell/paywall 文本判据消失 | 真实样本出现批量误判 |
| 搜索引擎适配拆成独立文件 | 新增 `adapters/` 目录与注册 API，2 跳导入方需核对；具体引擎内硬编码仍保留 | 注册 API 带来维护成本大于收益 |
| 完整移除 defuddle/jina 与 `use_proxy` 参数 | `read_url` 工具与 `/api/read` 契约破坏性变更；RSS 第二轮抓取改为只走 `render:true`；代理页无法再读取 | 线上公开页大量依赖阅读代理 |
| 移除记忆迁移与槽位兼容词表 | 旧库 `repair_self_identity_v13`、`backfill_functional_v7` 行为改变；生产存量可能需一次性修复 | 生产只读副本出现自我锚点或槽位冲突异常 |
| 保留 `core/models.py` 与 `Qdrant/bm25` | 模型名与稀疏槽名仍硬编码在契约中 | 出现实际未使用的模型常量或企业 Qdrant 不支持该 slot |

## 交付分档

| 阶段 | 范围 | 交付标准 |
|---|---|---|
| MVP | T1–T4 | 读判据去词表、契约与 utility 设置同步；两仓全量门禁通过 |
| 完整版 | T5–T11 | 搜索适配层、代理/分类器/图隔离、服务名与端口统一、模型事实结论落文档 |
| 增强 | T12 | `tests/eval/` 隐私脱敏、门禁补漏与历史改写（需单独授权） |

## 存储与迁移

| 场景 | 行为 |
|---|---|
| 首次运行（无数据文件） | 默认模板与 schema 生成新默认值，不落额外文件 |
| 有旧格式数据 | 生产配置中残留的 9 个已删 `read.*` 键按未知键保留；`demo-mcp` 服务名与 `use_proxy` 参数变更需同步契约与生成文件；记忆词表移除前对生产库做只读副本验证并备份 |
| 数据文件解码失败 | 不涉及新增解码结构；配置解码失败沿用 `ConfigManager` 现有回退 |
| 旧版本程序写回 | 旧版 `GatewayConfigWriter` 若写回已删键，新 schema 按未知键忽略；`use_proxy` 被旧版 RSS 传入时 `/api/read` 按未知键忽略（不启用代理） |
| 旧版本读到新数据 | 旧版读紧凑正文以外的原样 Markdown 形态无差异；`demo-mcp`→`mino-brain` 后旧版端口探测按 `service: "demo-mcp"` 校验会失败，须同版本升级 utility 与 gateway |

回滚：按各任务文件清单执行 `git checkout -- <文件>`，两仓契约同步后重跑 `--export-contracts`、`gen-config-schema.py`、`gen-runtime-contract.py`、`gen-tool-catalog.py`、`gen-memory-contract.py`；生产配置改动从备份恢复。历史提交改写不可逆，需独立备份克隆与用户授权。

## 性能与资源预算

| 项 | 上限 | 超限行为 | 超限后续跑与完整性 | 验收基线 |
|---|---|---|---|---|
| 字数下限判据 | `read.minChars`（默认 200） | `< minChars` 视为 `short`，所有层级失败返回 `failure_kind=too_short` | 继续尝试 `render` 层级，每层各判一次；无游标或续跑概念 | 短页不返回成功，长页不受影响 |
| `tests/eval/` 扫描 | 187 文件 / 411 MiB | 按 `TEXT_EXT` 限 130 文本文件；二进制与日志大文件跳过并列出清单 | 分批处理，输出命中文件与行号，.manifest 记录已脱敏与待授权项 | 门禁对忽略目录 0 私有路径命中 |

## 文件结构

| 文件 | 动作 | 职责 |
|---|---|---|
| `G/src/agent_gateway/services/read/read_service.py` | 修改 | 删除词表、代理层与 `detect_challenge`；`_assess` 按 `read.minChars` 判空/短/ok，原样返回 Markdown |
| `G/src/agent_gateway/services/fetch/http.py` | 修改 | 删除五组词表与文本检测；仅按 402/202 抛 `Paywall`/`Blocked` |
| `G/src/agent_gateway/core/config_schema.py` | 修改 | 删除 9 个 `read.*` 键、重排停用词键；新增 `search.engines.adFilters`；端口引用统一常量 |
| `G/src/agent_gateway/core/tool_text.py`、`cli/api_contract.py`、`services/protocol/{tool_schema,tool_registration}.py`、`services/edge/routes.py`、`services/rest/routes.py` | 修改 | 移除 `use_proxy` 参数描述与处理 |
| `G/src/agent_gateway/services/search/adapters/` | 新建 | 引擎适配注册协议与各引擎解析、引擎页判定、Wikipedia API、跳转解析、百度广告过滤 |
| `G/src/agent_gateway/services/search/engines.py` | 修改 | 保留协议/级联/健康度/相关性，改从 `adapters` 注册表获取引擎能力 |
| `G/src/agent_gateway/services/search/web_search.py` | 修改 | 门面兼容转发；RSS 第二轮抓取改 `render:true` |
| `G/src/agent_gateway/services/proxy/proxy_client.py` | 修改 | 内置三组默认表改为空，默认来源迁生产配置与 schema/契约 |
| `G/src/agent_gateway/services/proxy/proxy_rewrite.py` | 修改 | 补充标准错误判型与常见上游错误文本 |
| `G/src/agent_gateway/services/classifier/adapters/` | 新建 | `CliAdapter` 协议与 `python_heredoc` 隔离适配文件 |
| `G/src/agent_gateway/services/classifier/providers/python_heredoc.py` | 修改 | 词表与抽取逻辑迁入隔离适配文件，由 `providers.yaml` 注册 |
| `G/src/agent_gateway/services/graph/adapters/` | 新建 | `SYSTEM_PREFIXES`、`JS_ALIASES` 与语言适配注册表 |
| `G/src/agent_gateway/core/project_config.py`、`core/observability.py`、`core/conventions.py` | 修改 | 删 `_SECRET_KEY` 与拒绝事件；`MCP_SERVICE_NAME="mino-brain"`、端口常量 |
| `G/src/agent_gateway/core/config_defaults.py`、`services/retrieval/pipeline.py` | 修改 | 删重排停用词默认值与过滤逻辑 |
| `G/src/agent_gateway/services/memory/{anchor_facts,self_migration,self_migration_v13,anchors,facts,store,entities}.py` | 修改 | 移除迁移与兼容词表及运行期自我修复/槽位兼容分支 |
| `G/src/agent_gateway/scripts/check_overfitting.py`、`scripts/check_ports.py` | 修改/新建 | 补忽略目录扫描参数；新增端口字面量门禁 |
| `G/contracts/*.json` | 重新导出 | 与 `config_schema.py`、服务名、端口、`use_proxy` 变更一致 |
| `G/docs/{zh,en}/**`、`tests/**` | 修改 | 同步全部行为变更与回归测试 |
| `U/Sources/Gateway/*.json` | 同步 | 与 gateway `contracts/*.json` 逐字节一致 |
| `U/Sources/Core/{GatewayConfigSchema,GatewayRuntimeContract,GatewayToolCatalog,GatewayMemoryContract,ConfigTypes,GatewayConfigWriter}.swift` | 重生成/修改 | 契约生成常量与宿主配置模型/写盘 |
| `U/Sources/App/SettingsCatalog.swift`、`Sources/App/Settings/{SettingsBasicViews,SettingsProxyView,SettingsModel}.swift` | 修改 | `read.minChars`、`search.engines.adFilters`、`clientText` 设置面 |
| `U/Sources/Resources/{default-config.yaml,zh-Hans.json,en.json}` | 修改 | 默认值与 i18n，运行 `gen-l10n.py` |
| `U/Sources/{MCP,RSS}/*.swift` | 修改 | 服务名消费点、RSS 第二轮抓取去 `use_proxy` |
| `U/docs/{zh,en}/**`、`.claude/docs/architecture/*.md` | 修改 | 配置参考与架构说明同步 |
| `U/scripts/check-*.py`、`scripts/e2e-settings.sh` | 修改 | 接入端口门禁与设置覆盖校验 |

## 依赖图

```mermaid
flowchart TD
    T1[任务 1：读判据去词表] --> T2[任务 2：gateway 契约与文档]
    T2 --> T3[任务 3：utility 配置面与 UI]
    T3 --> T4[任务 4：utility 文档对账]
    T4 --> T5[任务 5：搜索适配层分离与广告过滤]
    T5 --> T6[任务 6：移除 defuddle/jina 与 use_proxy]
    T6 --> T7[任务 7：停用词/密钥/记忆词表移除]
    T7 --> T8[任务 8：代理与分类器隔离]
    T8 --> T9[任务 9：graph 适配隔离]
    T9 --> T10[任务 10：服务名与端口统一]
    T10 --> T11[任务 11：模型与 bm25 事实落文档]
    T11 --> T12[任务 12：评测数据脱敏与门禁]
```

## 改动后架构图

```mermaid
flowchart TD
    Entry[read_url / POST /api/read] --> Route[_route: PDF 与 host 检查]
    Route --> Fetch[_fetch_local / _fetch_rendered]
    Fetch --> Http[http.get_text / _request]
    Http --> Status{HTTP 状态}
    Status -->|402| Paywall[Paywall -> ERROR_PAYWALL]
    Status -->|202| Blocked[Blocked -> ERROR_BLOCKED]
    Status -->|200 或其他| Extract[extract_article: trafilatura -> html_to_markdown]
    Extract --> Assess{len >= read.minChars?}
    Assess -->|是| Success[_success 返回原样 Markdown 与 title]
    Assess -->|否| Render[render 层级或 all_tiers_failed / too_short]
    Search[web_search.py 门面] --> Engines[engines.py 协议与级联]
    Engines --> Registry[adapters 注册协议]
    Registry --> Baidu[baidu 适配: 摘要/跳转]
    Engines --> AdFilter[search.engines.adFilters 通用域名正则过滤]
    Registry --> Others[其余 6 引擎 + Wikipedia + 跳转适配]
```

## 实现流程

```mermaid
flowchart TD
    Start[入口] --> Config[read.minChars 默认 200]
    Config --> Length{原样 Markdown 长度 < minChars?}
    Length -->|否| Output[输出原样 Markdown + attempts.status=ok]
    Length -->|是| Tier{还有 render 层级?}
    Tier -->|有| FetchNext[尝试 render 并重复字数判定]
    Tier -->|无| Fail[丢弃并返回失败 too_short]
    FetchNext --> Length
```

## 逻辑与取舍

```mermaid
flowchart TD
    Old[旧：五组词表 + headChars/shortPageChars/minLines + 代理兜底] -->|完整移除| New[新：原样 Markdown + read.minChars + render]
    New --> Decision{是否需要区分登录壳/付费墙文本?}
    Decision -->|否，按用户处理意见| LengthOnly[只用字数丢弃，HTTP 402/202 保留协议分类]
    Decision -->|是，放弃方案| Rejected[恢复词表耦合，代价是内容词汇污染与双份默认]
    LengthOnly --> Tradeoff[代价：shell/paywall 文本判据消失，MCP read_url 与 RSS 共用字数下限]
```

## 任务

任务清单、勾选框与检查点见同目录 `tasks.md`。任务 1–4 为读判据批次，5–11 为其余代码与契约批次，12 为需单独授权的隐私与历史批次。

## 检查点

### 检查点 A（任务 1–4 后）

- [ ] gateway 全量测试与契约、配置 schema、文档检查通过；词表在源码、契约与文档 0 命中
- [ ] 两仓契约逐字节一致，`GatewayConfigSchema.swift` 与契约一致；utility 设置 E2E 与文档门禁通过

### 检查点 B（任务 5–11 后）

- [ ] 搜索适配层、代理、分类器、图、服务名、端口全部落地；两仓全量测试、契约、文档、过拟合、端口门禁通过
- [ ] 生产配置改动（若有）已备份并只读核对；未提交、未部署

### 检查点 C（任务 12，需单独授权）

- [ ] `tests/eval/` 门禁可扫描忽略目录，私有样本脱敏或移出仓库
- [ ] 历史提交改写仅在用户明确授权后执行，未授权则只交付清单与待办

## 未覆盖输入类

| 输入或条件 | 期望行为 | 对应测试任务 |
|---|---|---|
| 空正文或纯 Markdown 语法 | `_assess` 返回 `empty`，全层失败 `all_tiers_failed` | 任务 1 |
| 正文长度恰好等于 `read.minChars` | 判为 `ok` | 任务 1 |
| `read.minChars=0` | 仅非空正文判为 `ok` | 任务 1 |
| HTTP 402 / 202 | `paywall` / `blocked` 协议分类保留 | 任务 1 |
| 百度广告链接与 `s-data` 摘要 | 广告按可配置正则过滤，`s-data` 解析移除后走通用摘要 | 任务 5 |
| 生产配置残留已删键 | 按未知键忽略，设置保存不误报 | 任务 3、10 |

## 风险与回滚

| 风险 | 影响 | 缓解 | 回滚 |
|---|---|---|---|
| 登录壳/付费墙短正文不再由文本识别 | 中：RSS 失败文案由「付费墙限制」变为「内容过短」 | HTTP 402 仍直判 `paywall`；RSS 已有 `too_short` 文案 | `git checkout --` 对应源码并 `--export-contracts` |
| 移除 `use_proxy` 破坏 MCP/REST 契约 | 高：旧客户端传入 `use_proxy` 需兼容 | 服务端忽略未知键，文档与工具目录同版更新；RSS 第二轮改 `render:true` | 恢复 `tool_text.py`/`tool_schema.py`/`read_service.py` 与 `contracts/tools.json` |
| 记忆迁移/槽位词表移除改变旧库修复 | 高：生产 `repair_self_identity_v13` 与槽位冲突判定变化 | 生产库只读副本先验证并备份 | 恢复 `services/memory/*` 并从备份还原数据库 |
| `demo-mcp`→`mino-brain` 与两仓不同步 | 高：旧 utility 端口探测按旧服务名校验失败 | 两仓同批升级；生成 `GatewayRuntimeContract.swift` 并跑契约逐字节比对 | 恢复 `conventions.py`/`tools_contract.py`/`contracts/{tools,runtime}.json` 与 utility 镜像 |
| `tests/eval/` 处理触及隐私与历史 | 高：不可逆、合规风险 | 先脱敏与移出仓库，历史改写仅在单独授权后于镜像克隆执行 | 从备份克隆恢复；禁止在原始仓直接改写历史 |

## 开放问题

- 无阻塞问题。`core/models.py` 与 `Qdrant/bm25` 经核查均为在用，按事实保留；`tests/eval/` 历史提交改写需用户单独授权，未授权不执行。

## 批准记录

- 状态：待批准
- 批准人：
- 批准时间：
