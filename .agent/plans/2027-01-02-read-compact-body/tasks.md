# 全量清理任务清单

方案与约束见同目录 `plan.md`。路径缩写：`G` = `G（agent-gateway 仓）`，`U` = `U（utility 仓）`。

- [x] T1 gateway 读判据去词表与短正文丢弃（依赖：无，规模：M）
- [x] T2 gateway 读判据契约与双语文档（依赖：T1，规模：S）
- [x] T3 utility 读判据配置面与设置界面（依赖：T2，规模：M）
- [x] T4 utility 读判据文档对账（依赖：T3，规模：S）
- [x] T5 搜索协议与适配层分离、广告过滤配置、移除 `s-data`（依赖：T4，规模：L）
- [x] T6 移除 defuddle.md / r.jina.ai 与 `use_proxy` 参数（依赖：T5，规模：M）
- [x] T7 移除重排停用词、`_SECRET_KEY` 与记忆迁移/兼容词表（依赖：T6，规模：L）
- [x] T8 代理默认表迁移与分类器 CLI 适配隔离（依赖：T7，规模：M）
- [x] T9 graph 解析前缀与路径别名适配隔离（依赖：T8，规模：S）
- [x] T10 服务名 `mino-brain` 与端口统一常量及门禁（依赖：T9，规模：M）
- [x] T11 模型身份与 `Qdrant/bm25` 事实结论落文档（依赖：T10，规模：S）
- [x] T12 `tests/eval/` 隐私脱敏、门禁补漏与历史改写（需单独授权，规模：L）

## 检查点 A（T1–T4）

- [ ] `cd G && python3 -m unittest discover -s tests -q` 全量通过
- [ ] `cd G && agent-gateway --export-contracts && agent-gateway --check-contracts && agent-gateway --check-config-schema && python3 scripts/check_docs.py` 退出码 0
- [ ] 五组词表与 `shortPageChars`/`headChars`/`minLines` 在源码、契约、文档 0 命中
- [ ] 正文保持 `extract_article` 原样 Markdown，无紧凑化逻辑
- [ ] `cd U && python3 scripts/gen-config-schema.py --check && python3 scripts/check-contracts.py && python3 scripts/gen-l10n.py --check && bash scripts/run-tests.sh && bash scripts/e2e-settings.sh` 退出码 0
- [ ] `U/Sources/Gateway/config.json` 与 `G/contracts/config.json` 逐字节一致

## 检查点 B（T5–T11）

- [ ] `cd G && python3 -m unittest discover -s tests -q` 与 `cd U && bash scripts/run-tests.sh` 全量通过
- [ ] 两仓全部 `contracts/*.json` / `Sources/Gateway/*.json` 逐字节一致，全部生成 Swift 文件与契约一致
- [ ] `cd G && python3 scripts/check_docs.py && python3 scripts/check_overfitting.py && python3 scripts/check_ports.py` 退出码 0
- [ ] `cd U && python3 scripts/check-docs.py && python3 scripts/check-doc-contracts.py && python3 scripts/check-overfitting.py && bash scripts/e2e-settings.sh` 退出码 0
- [ ] 生产配置改动（若有）已备份并只读核对；未提交、未部署

## 检查点 C（T12，需单独授权）

- [x] 门禁支持扫描被忽略目录，私有词表已配置
- [x] `tests/eval/` 私有路径脱敏、具体物件与品牌样本移出仓库或脱敏；命中 0
- [x] 历史提交改写仅在用户明确授权后于镜像克隆执行（未推送）

---

## T1 gateway 读判据去词表与短正文丢弃

**文件**：改 `G/src/agent_gateway/services/fetch/http.py:40-50,67-107,207-272,285-352`、`G/src/agent_gateway/services/read/read_service.py:58-100,141-166,228-255,267-293,417-654`、`G/src/agent_gateway/core/config_schema.py:1033-1095`；测 `G/tests/test_read_service.py`、`tests/test_web_layers.py`、`tests/test_config_contract.py`。

**接口**：消费 `config.yaml_value("read.minChars", 200)`；产出 `_assess(text: str) -> str`（`empty`/`short`/`ok`），`http._request` 去除 `detect_challenge`。

**验收**：五组词表与 3 个辅助键 0 命中；正文 ≥200 字判 `ok`，<200 字全层失败 `failure_kind=too_short`；返回原样 Markdown。

**验证**：`cd G && python3 -m unittest discover -s tests -q && agent-gateway --check-config-schema`。

**步骤**：写失败测试 → 跑测试确认失败 → 重写 `_assess` 并删词表与 `detect_challenge` → 跑全量测试确认通过。

## T2 gateway 读判据契约与双语文档

**文件**：重导出 `G/contracts/config.json`；改 `G/docs/{zh,en}/guides/web-access.md`、`docs/{zh,en}/configuration.md`。

**接口**：消费 `config_schema.CONFIG_KEYS`；产出一致契约。

**验收**：契约删 8 个键、留 `read.minChars`；中英文指南改为字数丢弃与原样 Markdown。

**验证**：`cd G && agent-gateway --export-contracts && agent-gateway --check-contracts && python3 scripts/check_docs.py`。

**步骤**：重导出契约 → 同步双语文档 → 跑检查确认通过。

## T3 utility 读判据配置面与设置界面

**文件**：同步 `U/Sources/Gateway/config.json`、重生成 `U/Sources/Core/GatewayConfigSchema.swift`；改 `U/Sources/Resources/default-config.yaml`、`Sources/Core/ConfigTypes.swift:28-65`、`Sources/Core/GatewayConfigWriter.swift:30-75`、`Sources/App/SettingsCatalog.swift:37-39`、`Sources/App/Settings/SettingsBasicViews.swift:265-290`、`Sources/App/SettingsModel.swift:242-245`、`Sources/Resources/{zh-Hans,en}.json`。

**接口**：产出 `AppConfig.read.minChars`（默认 200）写入 `agent-gateway.yaml` 的 `read.minChars`，设置页 `SearchSettingsView` 暴露该控件。

**验收**：非默认值确实写入网关配置；设置覆盖与往返一致、生产配置哈希未变；旧词表残留不被误报。

**验证**：`cd U && python3 scripts/gen-config-schema.py --check && python3 scripts/check-contracts.py && python3 scripts/gen-l10n.py --check && bash scripts/run-tests.sh && bash scripts/e2e-settings.sh`。

**步骤**：同步契约与生成 Swift → 加模板/模型/写盘/目录/表单/校验/i18n → 跑测试与 E2E。

## T4 utility 读判据文档对账

**文件**：改 `U/docs/{zh,en}/configuration.md`、`.claude/docs/architecture/config.md`、`docs/zh/guides/rss.md`（失败分类口径）。

**验收**：中英文文档与设置界面、契约四方一致，无词表键描述。

**验证**：`cd U && python3 scripts/check-docs.py && python3 scripts/check-doc-contracts.py && python3 scripts/check-overfitting.py`。

## T5 搜索协议与适配层分离、广告过滤配置、移除 `s-data`

**文件**：新建 `G/src/agent_gateway/services/search/adapters/{__init__,base,bing,duckduckgo,brave,sogou,so360,baidu,marginalia,wikipedia,jumps}.py`；改 `G/src/agent_gateway/services/search/engines.py:263-304,307-575,578-689,709-839,918-1098`、`G/src/agent_gateway/core/config_schema.py:1447-1520`、`G/src/agent_gateway/services/search/web_search.py`；同步 `G/contracts/config.json` → `U/Sources/Gateway/config.json` → `U/Sources/Core/GatewayConfigSchema.swift` → `U/Sources/Resources/default-config.yaml`、`ConfigTypes.swift:69-95`、`SettingsCatalog.swift:37-39`、`SettingsBasicViews.swift:265-290`、`SettingsModel.swift:242-246`、`Sources/Resources/{zh-Hans,en}.json`；改 `G/docs/{zh,en}/configuration.md`、`U/docs/{zh,en}/configuration.md`；测 `G/tests/test_web_layers.py:270-279,308-329`、`tests/test_engine_config.py`、`tests/test_search_runtime.py`、`G/scripts/check-web-search.py:181-223,243-254`。

**接口**：`adapters.base` 定义 `SearchAdapter` 协议（`name`、`engine_pages`、`parse(html)`、`resolve_jump(url)`）；`register_adapter` 注册 API；广告域名正则过滤在协议层统一执行，读取通用键 `search.engines.adFilters`（对所有引擎生效，默认 4 条现有百度广告域名模式）；`_AD_URL_MARKERS` 默认值迁出 `engines.py`；`_BAIDU_SDATA_RE`/`_baidu_summary` 完整移除，摘要回退通用 CSS 类。

**验收**：`_ENGINE_PAGES`、Wikipedia 三端点、跳转解析、广告域名在 `engines.py` 0 命中，均由 `adapters/` 提供；`search.engines.adFilters` 为通用规则、对所有引擎生效、支持正则且默认 4 条生效；`s-data` 解析 0 命中；`check-web-search.py` 百度广告/落地页/摘要用例通过。

**验证**：`cd G && python3 -m unittest discover -s tests -q && python3 scripts/check-web-search.py --self-check-only && agent-gateway --export-contracts && agent-gateway --check-contracts && agent-gateway --check-config-schema`；`cd U && python3 scripts/gen-config-schema.py --check && bash scripts/run-tests.sh && bash scripts/e2e-settings.sh`。

**步骤**：写适配协议与注册测试 → 迁移 7 引擎解析/引擎页/Wikipedia/跳转 → 加 `adFilters` 配置与 utility UI → 删 `s-data` → 同步契约与文档 → 全量验证。

## T6 移除 defuddle.md / r.jina.ai 与 `use_proxy`

**文件**：改 `G/src/agent_gateway/services/read/read_service.py:4,283-293,417,507-513`、`core/tool_text.py:138-141`、`cli/api_contract.py:166`、`services/protocol/{tool_schema,tool_registration}.py`、`services/edge/routes.py:328-332`、`services/rest/routes.py:56`、`U/Sources/RSS/RSSDigestService.swift`（第二轮 `read_url(use_proxy:false, render:false)` 与第一轮 `use_proxy:true`）；同步 `G/contracts/{tools,api}.json` → `U/Sources/Gateway/{tools,api}.json` → `U/Sources/Core/GatewayToolCatalog.swift`；改 `G/docs/{zh,en}/guides/web-access.md`、`U/.claude/docs/architecture/{rss,mcp-server}.md`；测 `G/tests/test_web_layers.py:408-527,695-705`。

**接口**：`read_url(url, max_chars=0, render=False)` 与 `/api/read` 不再接受/使用 `use_proxy`；RSS 第二轮改为 `render:true`。

**验收**：`defuddle.md`、`r.jina.ai`、`use_proxy` 在两仓源码、契约、工具描述与文档 0 命中；render 回退测试通过。

**验证**：`cd G && python3 -m unittest discover -s tests -q && agent-gateway --export-contracts && agent-gateway --check-contracts`；`cd U && python3 scripts/gen-tool-catalog.py --check && bash scripts/run-tests.sh`。

## T7 移除重排停用词、`_SECRET_KEY` 与记忆迁移/兼容词表

**文件**：改 `G/src/agent_gateway/core/config_defaults.py:17-32`、`services/retrieval/pipeline.py:52-62,455-481`、`core/project_config.py:28-32,96-108,126-127`、`core/observability.py:177,1466,1863`、`services/memory/{anchor_facts,self_migration,self_migration_v13,anchors,facts,store,entities}.py`（含 `anchors.py:671-674`、`self_migration_v13.py:718`、`facts.py:159-172`、`store.py:830`）；同步 `G/contracts/{config,memory,graph-protocol,observability}.json` → `U/Sources/Gateway/*.json` → `U/Sources/Core/GatewayConfigSchema.swift`、`GatewayMemoryContract.swift`；改 `G/docs/en/guides/retrieval.md:69`、`G/cli/runtime_contracts.py:238`；测 `G/tests/test_retrieval_pipeline.py:927-940`、`tests/test_project_config.py:85-109`、`tests/test_observability_contract.py:203`、`tests/test_self_anchor_language.py`、`tests/test_schema_v13_migration.py`、`tests/test_facts.py`、`tests/test_fact_backfill.py`、`tests/test_entities.py`。

**接口**：`pipeline._rerank_rescue_stopwords` 移除，覆盖率直接词面计算；`project_config._strip_secrets` 与 `PROJECT_CONFIG_SECRET_REJECTED` 移除；`LEGACY_SELF_ENTITY_NAME`/`_V7_LEGACY_SELF_REF_ALIASES`/`_SELF_NAMES`/`LEGACY_SINGLE_VALUE_SLOTS`/`LEGACY_MULTI_VALUE_SLOTS` 移除，运行期统一按 `role='self'` 与通用槽位规则。

**验收**：上述词表在源码与契约 0 命中；生产库只读副本上 `connect()` 与槽位冲突判定无异常；`self_migration_v13` 与 `backfill_functional_v7` 旧入口随兼容路径移除。

**验证**：`cd G && python3 -m unittest discover -s tests -q && agent-gateway --export-contracts && agent-gateway --check-contracts && agent-gateway --check-config-schema && python3 scripts/check_overfitting.py`；生产只读副本备份与干跑由用户授权后执行。

**步骤**：先做生产库只读副本验证与备份 → 写失败测试 → 逐组删词表与分支 → 同步契约与文档 → 全量测试。

## T8 代理默认表迁移与分类器 CLI 适配隔离

**文件**：改 `G/src/agent_gateway/services/proxy/proxy_client.py:16-33,36-75,109`、`core/config.py:769-786`、`core/config_schema.py:1187-1195`、`contracts/{proxy,config,env}.json`、`U/Sources/Resources/default-config.yaml:177-181`、`ConfigTypes.swift:450,456,615-635`、`SettingsProxyView.swift:153-174`、`SettingsModel.swift:145-155,613-617`、`SettingsCatalog.swift:154-157`、生产 `~/.config/utility/{config.yaml,agent-gateway.yaml}` 的 `server.proxy.clientText` 三组默认（先备份）；改 `G/src/agent_gateway/services/proxy/proxy_rewrite.py:266-272,319-327,349-404,964-983`；新建 `G/src/agent_gateway/services/classifier/adapters/{__init__,cli_spec,python_heredoc}.py`，改 `providers/python_heredoc.py`、`providers/__init__.py:16,101-134`、`defaults/providers.yaml`；测 `G/tests/test_config_unified.py`、`tests/test_token_proxy.py:1344-1357,2552-2606,2867`、`tests/test_classifier_local.py`。

**接口**：`CliAdapter` Protocol 与 `register_cli_adapter`；`proxy_client.DEFAULT_*` 三组默认为空，实际值来自生产配置 `server.proxy.clientText`。

**验收**：`proxy_client.py` 无 Claude Code 具体字面量，生产配置含三组列表；400/503 判型补充标准错误文本且行为不变；`python_heredoc` 词表仅存于 `classifier/adapters/` 且注册协议可容纳其他 CLI。

**验证**：`cd G && python3 -m unittest discover -s tests -q && agent-gateway --export-contracts && agent-gateway --check-contracts`；`cd U && bash scripts/run-tests.sh && bash scripts/e2e-settings.sh`。

## T9 graph 解析前缀与路径别名适配隔离

**文件**：新建 `G/src/agent_gateway/services/graph/adapters/{__init__,objc,js}.py`；改 `services/graph/parsers/objc.py:17,116,120`、`services/graph/resolver.py:209,238-240`、`parsers/__init__.py:32-48`；测 `G/tests/graph/test_parsers_objc.py`、`tests/graph/test_resolver.py:256`、`tests/graph/test_regressions.py`。

**接口**：`adapters/__init__.py` 暴露 `system_prefixes(language)` 与 `path_aliases(language)`；`objc.py` 与 `resolver.py` 经适配层读取。

**验收**：`SYSTEM_PREFIXES` 与 `JS_ALIASES` 字面量仅在 `adapters/` 内；graph 测试与索引行为不变。

**验证**：`cd G && python3 -m unittest discover -s tests/graph -q && python3 -m unittest discover -s tests -q`。

## T10 服务名 `mino-brain` 与端口统一常量及门禁

**文件**：改 `G/src/agent_gateway/core/conventions.py:36`（`MCP_SERVICE_NAME="mino-brain"`、新增 `DEFAULT_EDGE_PORT=9001`、`DEFAULT_PROXY_PORT=8613`）、`cli/tools_contract.py:226`、`core/config_schema.py:1126,1138`、`core/config.py:342`、`cli/minod.py:37-38,107,109`、`cli/runtime_contracts.py:414,416,508,510`、`cli/proxy_contract.py:208`、`cli/runtime_status.py:55`、`services/edge/{app,routes,server}.py`；新建 `G/scripts/check_ports.py` 并接入 `.githooks/run_checks.py`；同步 `G/contracts/{tools,runtime,config,proxy}.json` → `U/Sources/Gateway/*.json` → 重生成 `U/Sources/Core/GatewayRuntimeContract.swift`、`GatewayConfigSchema.swift`；改 `U/Sources/MCP/{GatewayProcessSupervisor,PythonDaemon,MCPProcessManager}.swift` 与测试、两仓文档与 `.agent` 记录；测 `G/tests/test_edge_server.py:262`、`tests/test_extended_contracts.py:500,508`、`U/tests/UtilityTests/GatewayProcessSupervisorTests.swift:215`。

**接口**：`conventions.DEFAULT_EDGE_PORT` / `DEFAULT_PROXY_PORT` / `MCP_SERVICE_NAME` 为两仓唯一来源，经契约生成 Swift 常量。

**验收**：`demo-mcp` 在运行源码、契约、生成 Swift 与消费代码 0 命中；9001/8613 在 gateway 运行源码仅出现于 `conventions.py`（脚本与测试例外）；`check_ports.py` 对违规字面量返回非 0。

**验证**：`cd G && python3 -m unittest discover -s tests -q && agent-gateway --export-contracts && agent-gateway --check-contracts && python3 scripts/check_ports.py`；`cd U && python3 scripts/gen-runtime-contract.py --check && bash scripts/run-tests.sh`。

## T11 模型身份与 `Qdrant/bm25` 事实结论落文档

**文件**：改 `G/docs/{zh,en}/configuration.md`、`U/docs/{zh,en}/configuration.md`、`.claude/docs/architecture/{memory-brain,contracts}.md`；无需改代码。

**验收**：文档写明 `core/models.py` 默认模型与 `LEGACY_TAG` 因生产索引名与契约目录在用而保留，`Qdrant/bm25` 因 mem0 集合 sparse slot 与企业共享 Qdrant 兼容而保留，并注明对应文件与契约位置。

**验证**：`cd G && python3 scripts/check_docs.py && python3 scripts/check_overfitting.py`；`cd U && python3 scripts/check-docs.py && python3 scripts/check-overfitting.py`。

## T12 `tests/eval/` 隐私脱敏、门禁补漏与历史改写

**文件**：改 `G/scripts/check_overfitting.py:136,187-233,498-540`（新增 `--include-ignored` 与私有词表配置说明）、`G/.githooks/run_checks.py`、`G/docs/{zh,en}/development.md`、`docs/{zh,en}/contracts.md`；处理 `G/tests/eval/` 187 文件；历史提交改写另案。

**接口**：`check_overfitting.py --include-ignored` 对指定被忽略目录启用 `os.walk` 扫描并读取私有词表。

**验收**：门禁扫描 `tests/eval/` 时私有路径命中可按清单定位；样本中 `<HOME>/`、具体物件与品牌全部脱敏或移出仓库；未授权前不执行历史改写。

**验证**：`cd G && python3 scripts/check_overfitting.py --include-ignored --repo tests/eval` 私有路径命中 0（脱敏后），全量门禁 `agent-gateway --check-contracts`、`check_docs.py` 通过。

**步骤**：先输出 187 文件分类与脱敏方案待用户授权 → 脱敏/移出仓库（删除一律移入废纸篓）→ 补门禁参数与私有词表 → 复扫验证；历史改写仅在单独授权后于镜像克隆执行。
