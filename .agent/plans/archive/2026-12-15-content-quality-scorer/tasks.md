# 通用内容质量判别器与 RSS 筛选接入 任务清单

## 任务 1：质量配置、类型与 env 契约登记

**文件**

- 新建：`/Users/<user>/Documents/demo-workspace/projects/agent-gateway/src/agent_gateway/services/quality/__init__.py`
- 新建：`/Users/<user>/Documents/demo-workspace/projects/agent-gateway/src/agent_gateway/services/quality/types.py`
- 新建：`/Users/<user>/Documents/demo-workspace/projects/agent-gateway/src/agent_gateway/services/quality/config.py`
- 修改：`/Users/<user>/Documents/demo-workspace/projects/agent-gateway/src/agent_gateway/core/config.py:42-83`
- 测试：`/Users/<user>/Documents/demo-workspace/projects/agent-gateway/tests/test_quality_config.py`

**接口**

- 消费：`core.config.get(key, default)`、`core.config_loader.value(dotted, default)`、`core.paths.gateway_cache()`、`core.log_utils.setup_logging`
- 产出：
  - `DimensionSpec(name: str, weight: float, description: str)`
  - `QualityProfile(name: str, prompt: str, max_chars: int, engines: tuple[str, ...], dimensions: tuple[DimensionSpec, ...])`
  - `QualityInput(item_id: str, text: str, title: str = "", source: str = "")`
  - `EngineResult(engine: str, ok: bool, score: float | None, dimensions: list[dict], signals: list[str], reasons: list[str], error_code: str = "", degraded: bool = False, short_circuit: bool = False)`
  - 错误码常量：`empty_text`、`empty_items`、`unknown_profile`、`too_many_items`、`too_many_chars`、`llm_unavailable`、`llm_timeout`、`invalid_response`、`truncated_response`、`deadline_exceeded`、`circuit_open`、`no_engine`、`internal_error`
  - `QualityConfig(enabled: bool, db_path: str, pipeline: tuple[str, ...], profiles: dict[str, QualityProfile], llm: LlmConfig, rules: RuleConfig, cache: CacheConfig, observe: ObserveConfig)`
  - `load_quality_config() -> QualityConfig`（默认 profile `default`：prompt `quality_score`，max_chars 12000，维度 depth 0.25 / originality 0.20 / evidence 0.20 / density 0.20 / actionability 0.15）
  - `DEFAULT_PROFILE_NAME = "default"`

配置键（YAML 路径 → env，全部经 `config.get` 读取并进 `_YAML_FALLBACKS`）：`quality.enabled → QUALITY_ENABLED`、`quality.pipeline → QUALITY_PIPELINE`、`quality.profiles → QUALITY_PROFILES`（JSON）、`quality.llm.timeout → QUALITY_LLM_TIMEOUT`、`quality.llm.maxTokens → QUALITY_LLM_MAX_TOKENS`、`quality.llm.concurrency → QUALITY_LLM_CONCURRENCY`、`quality.llm.maxAttempts → QUALITY_LLM_MAX_ATTEMPTS`、`quality.llm.circuitThreshold → QUALITY_LLM_CIRCUIT_THRESHOLD`、`quality.llm.circuitCooldown → QUALITY_LLM_CIRCUIT_COOLDOWN`、`quality.rules.minChars → QUALITY_RULES_MIN_CHARS`、`quality.cache.enabled → QUALITY_CACHE_ENABLED`、`quality.cache.ttlDays → QUALITY_CACHE_TTL_DAYS`、`quality.cache.maxEntries → QUALITY_CACHE_MAX_ENTRIES`、`quality.observe.statsRetentionDays → QUALITY_STATS_RETENTION_DAYS`、`quality.dbPath → QUALITY_DB_PATH`（空则 `gateway_cache()/quality.sqlite`）。

**验收**

- [x] 无配置文件时加载出全部默认值，profile 权重合计 1.0，字段越界被钳制到计划预算范围
- [x] env 覆盖 YAML；`QUALITY_PROFILES` 非法 JSON 时回退默认 profile 并记 warning
- [x] `config.get` 出现全部 `QUALITY_*` 字面量，契约扫描可收集

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_quality_config`
- 期望：`OK` 且 0 失败；`ruff check src tests scripts` 退出 0

**依赖 / 规模**：无 / S

- [x] 步骤 1：写失败测试，断言默认配置、env 覆盖、非法 profiles 回退与字段钳制
- [x] 步骤 2：运行验证命令，确认失败
- [x] 步骤 3：实现 `types.py`、`config.py` 与 `_YAML_FALLBACKS` 登记
- [x] 步骤 4：运行验证命令，确认通过
- [x] 步骤 5：本地验证后标记完成，提交需用户明确授权

## 任务 2：规则/LLM 引擎、注册表与双语提示词

**文件**

- 新建：`/Users/<user>/Documents/demo-workspace/projects/agent-gateway/src/agent_gateway/services/quality/engines.py`
- 新建：`/Users/<user>/Documents/demo-workspace/projects/agent-gateway/src/agent_gateway/prompts/zh-Hans/quality_score.md`
- 新建：`/Users/<user>/Documents/demo-workspace/projects/agent-gateway/src/agent_gateway/prompts/en/quality_score.md`
- 测试：`/Users/<user>/Documents/demo-workspace/projects/agent-gateway/tests/test_quality_engines.py`

**接口**

- 消费：`QualityInput`、`QualityProfile`、`QualityConfig`、`llm_client.chat(..., raise_on_error=True)`、`llm_client.parse_json`、`prompt_loader.prompt(feature, **vars)`、`prompt_loader.missing_json_keys(feature, parsed)`
- 产出：
  - `ScorerEngine(Protocol)`：`name: str`，`evaluate(inp: QualityInput, profile: QualityProfile, cfg: QualityConfig, *, timeout: float) -> EngineResult`
  - `RuleEngine`：正文去空白 < `rules.minChars` 时返回 `ok=True, score=0.0, signals=["too_short"], short_circuit=True, engine="rule"`；否则计算 `link_heavy`（URL/链接字符占比 ≥0.5）与 `low_line_variety`（非空行 ≥5 且唯一行占比 <0.5）信号，`score=None`
  - `LLMEngine`：渲染 `profile.prompt`，占位符 `title`、`source`、`dimensions_text`、`signals_text`、`reason_language`、`content`；`json_keys: [dimensions, reasons]`；按 profile 维度校验 0-100 数值并加权归一得到 `score`；`LLMClientError.kind == "unconfigured"` → `llm_unavailable`、超时 → `llm_timeout`、HTTP/网络 → `llm_unavailable`、`truncated` → `truncated_response`、JSON/维度缺失/越界 → `invalid_response`；在 `timeout` 预算内最多 `cfg.llm.maxAttempts` 次，退避 0.5 s
  - `ENGINE_REGISTRY`、`register_engine(name: str, factory: Callable[[], ScorerEngine])`、`resolve_engines(names: Iterable[str]) -> list[ScorerEngine]`（未知引擎记 warning 并跳过）

**验收**

- [x] 两份提示词通过 `prompt_loader.template("quality_score")` 自检，含 front-matter `name/placeholders/json_keys`
- [x] 规则短路样本不调用 `llm_client.chat`；`minChars=0` 时不短路
- [x] mock LLM 返回合法 JSON 时按权重算分；返回截断/非 JSON 时按错误码失败；注册自定义引擎可被 `resolve_engines` 取出

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_quality_engines`
- 期望：`OK` 且 0 失败；`ruff format --check src tests scripts`、`ruff check src tests scripts` 退出 0

**依赖 / 规模**：T1 / M

- [x] 步骤 1：写失败测试，覆盖规则短路、LLM 解析与错误码、注册表
- [x] 步骤 2：运行验证命令，确认失败
- [x] 步骤 3：新建中英提示词与 `engines.py`
- [x] 步骤 4：运行验证命令，确认通过
- [x] 步骤 5：本地验证后标记完成，提交需用户明确授权

## 任务 3：服务编排、缓存、事件存储与熔断

**文件**

- 新建：`/Users/<user>/Documents/demo-workspace/projects/agent-gateway/src/agent_gateway/services/quality/store.py`
- 新建：`/Users/<user>/Documents/demo-workspace/projects/agent-gateway/src/agent_gateway/services/quality/service.py`
- 测试：`/Users/<user>/Documents/demo-workspace/projects/agent-gateway/tests/test_quality_service.py`

**接口**

- 消费：`load_quality_config`、`resolve_engines`、`ENGINE_REGISTRY`、`llm_client.default_target().model`、`core.trace_context.new_id`、`core.log_utils.setup_logging("quality", json_format=True)`
- 产出：
  - `QualityStore(db_path: str = "")`：`cache_get(key: str) -> dict | None`、`cache_put(key: str, result: dict) -> None`、`record_event(result: dict) -> None`、`stats(days: int = 7) -> dict`、`prune() -> dict`；SQLite `quality_cache(cache_key PRIMARY KEY, created_at, expires_at, result_json)` 与 `quality_events(id, created_at, trace_id, profile, engine, status, ok, score, dimensions_json, signals_json, error_code, chars, truncated, cached, elapsed_ms)`，懒建库、`user_version=1`、WAL、`busy_timeout=1000`；任何 SQLite 异常只记 warning 并降级
  - `score_text(text: str, *, title="", source="", profile="default", reason_language="", max_chars: int | None = None, timeout: float | None = None, item_id: str = "", caller: str = "api", trace_id: str = "") -> dict`：返回项结果 `{id, ok, score, dimensions, reasons, signals, engine, degraded, truncated, cached, error_code, chars, elapsed_ms, trace_id}`（`id` 取入参 `item_id`，缺省为空串）
  - `score_batch(items: list[dict], *, profile="default", reason_language="", max_chars=None, timeout=None, concurrency=None, caller="api", trace_id="") -> dict`：每项 `id` 取 `item.get("id", str(index))`；返回 `{ok, trace_id, results, stats: {total, ok, failed, cached, degraded, elapsed_ms}, error_code}`；多线程池上限=并发配置，总时限用逐项剩余时间
  - `stats(days: int = 7) -> dict`、`health_snapshot() -> dict`、`reset_state() -> None`
  - 缓存键 = `sha256(profile + prompt 文本指纹 + model + 维度配置 + 截断后正文)`；TTL 30 天；缓存命中返回 `cached=True` 不调引擎
  - 熔断状态按 profile：连续失败达阈值打开，冷却后半开；打开期间返回 `circuit_open`
  - 校验：空白正文 `empty_text`；未知 profile `unknown_profile`；批量 0 条 `empty_items`、>50 条 `too_many_items`、总字符 >600000 `too_many_chars`；超 `max_chars` 截断并标 `truncated=True`

**验收**

- [x] mock LLM 批量 5 条中 1 条失败时返回 4 条 ok、1 条错误，`stats.ok=4/failed=1`；同时活动调用数不超过并发上限
- [x] 相同正文二次调用命中缓存（LLM 调用数不增，`cached=true`）；缓存/事件库损坏或抛错时评分仍成功
- [x] 批量超时限后剩余条目为 `deadline_exceeded`；连续 5 次失败后下一次返回 `circuit_open` 且不调 LLM

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_quality_service`
- 期望：`OK` 且 0 失败；`ruff format --check` / `ruff check` 退出 0

**依赖 / 规模**：T2 / M

- [x] 步骤 1：写失败测试，断言并发上限、部分失败、缓存命中、时限、熔断与库损坏降级
- [x] 步骤 2：运行验证命令，确认失败
- [x] 步骤 3：实现 `store.py` 与 `service.py`
- [x] 步骤 4：运行验证命令，确认通过
- [x] 步骤 5：本地验证后标记完成，提交需用户明确授权

## 任务 4：REST 端点与 `/health`

**文件**

- 修改：`/Users/<user>/Documents/demo-workspace/projects/agent-gateway/src/agent_gateway/services/mcp/server_rest.py:8-86`
- 修改：`/Users/<user>/Documents/demo-workspace/projects/agent-gateway/src/agent_gateway/services/mcp/server.py:248-257`
- 测试：`/Users/<user>/Documents/demo-workspace/projects/agent-gateway/tests/test_quality_rest.py`

**接口**

- 消费：`quality_service.score_text`、`quality_service.score_batch`、`quality_service.stats`、`quality_service.health_snapshot`
- 产出：
  - `POST /api/quality/score`：body `{text, title?, source?, profile?, reason_language?, max_chars?, timeout?}`；返回项结果 dict（含 `ok`/`trace_id`）
  - `POST /api/quality/score_batch`：body `{items: [{id?, text, title?, source?}], profile?, reason_language?, max_chars?, timeout?, concurrency?}`；返回 `score_batch` dict
  - `GET /api/quality/stats?days=7`：返回 `{ok: true, stats: ...}`，`days` 钳制 1-90
  - 非 dict body / JSON 解析失败 → 200 `{ok: false, error_code: "invalid_request"}`；处理函数捕获异常返回 200 `{ok: false, error_code: "internal_error"}` 并记日志
  - `/health` 增加 `payload["quality"] = health_snapshot()`，异常时记 `{"error": "..."}` 且状态仍 200

**验收**

- [x] TestClient 覆盖三端点正常与校验错误；批量返回保持输入 `id` 顺序
- [x] 服务抛异常时端点返回 200 `internal_error`，不产生 500
- [x] `/health` 含 `quality` 字段；quality 抛错时 `/health` 仍返回 `status=ok`

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_quality_rest tests.test_server_rest tests.test_mcp_http_surface`
- 期望：`OK` 且 0 失败；ruff format/check 退出 0

**依赖 / 规模**：T3 / S

- [x] 步骤 1：写失败测试，断言三端点与异常捕获、health 字段
- [x] 步骤 2：运行验证命令，确认失败
- [x] 步骤 3：实现 REST handler、路由登记与 health 字段
- [x] 步骤 4：运行验证命令，确认通过
- [x] 步骤 5：本地验证后标记完成，提交需用户明确授权

## 任务 5：契约导出、gateway 文档与扩展点回归

**文件**

- 修改：`/Users/<user>/Documents/demo-workspace/projects/agent-gateway/contracts/env.json`（由导出命令生成，不手改）
- 修改：`/Users/<user>/Documents/demo-workspace/projects/agent-gateway/README.md`
- 修改：`/Users/<user>/Documents/demo-workspace/projects/agent-gateway/README.zh.md`
- 修改：`/Users/<user>/Documents/demo-workspace/projects/agent-gateway/CLAUDE.md`
- 测试：`/Users/<user>/Documents/demo-workspace/projects/agent-gateway/tests/test_contracts.py`

**接口**

- 消费：`agent_gateway --export-contracts`、`contracts.collect_env_names()`、`tests/test_no_host_coupling.py`
- 产出：`env.json` 新增 15 个 `QUALITY_*` 键；文档说明配置键/默认值/预算/错误码/REST schema/新增引擎或 profile 的方法

**验收**

- [x] `contracts/env.json` 含全部 15 个 `QUALITY_*` 键，连续两次导出内容逐字节一致
- [x] 文档列出 `quality.*` YAML 键、`QUALITY_*` env、引擎注册与 profile 扩展步骤
- [x] 全量 gateway 测试与 `test_no_host_coupling` 通过

**验证**

- 命令：`.venv/bin/agent-gateway --export-contracts`
- 命令：`PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t .`
- 期望：导出后 `git diff --stat contracts/env.json` 仅新增键；`OK` 且 0 失败；`ruff format --check src tests scripts`、`ruff check src tests scripts` 退出 0

**依赖 / 规模**：T4 / S

- [x] 步骤 1：在 `test_contracts.py` 增加断言 `QUALITY_ENABLED` 与 `QUALITY_PROFILES` 可被收集
- [x] 步骤 2：运行测试确认失败
- [x] 步骤 3：导出 contracts 并补齐三份文档
- [x] 步骤 4：运行全量测试与 ruff，确认通过
- [x] 步骤 5：本地验证后标记完成，提交需用户明确授权

## 任务 6：utility 质量评分客户端与 RSS 配置

**文件**

- 修改：`/Users/<user>/Documents/demo-workspace/projects/utility/Sources/MCP/MCPClient.swift:22-115,117-182`
- 修改：`/Users/<user>/Documents/demo-workspace/projects/utility/Sources/Core/ConfigTypes.swift:704-741`
- 修改：`/Users/<user>/Documents/demo-workspace/projects/utility/Sources/Resources/default-config.yaml:365-387`
- 测试：`/Users/<user>/Documents/demo-workspace/projects/utility/Tests/UtilityTests/RSSQualityTests.swift`

**接口**

- 消费：`MCPClient.postJSON`、现有 `MCPError`、`RSSDailyConfig.init(from:)`
- 产出：
  - `RSSQualityConfig(mode: String = "off", profile: String = "default", threshold: Int = 60, maxChars: Int = 12000, timeout: Int = 180, batchSize: Int = 20, maxItems: Int = 100, onError: String = "keep")`，`RSSDailyConfig.quality` 缺省 `.init()`
  - `struct QualityScoreItem: Encodable { id, text, title, source }`
  - `struct QualityDimensionScore: Decodable { name, score, weight? }`
  - `struct QualityScoreResult: Decodable { id, ok, score?, dimensions?, reasons?, signals?, engine?, degraded?, truncated?, cached?, errorCode?, chars?, elapsedMs?, traceId? }`（snake_case mapping）
  - `struct QualityBatchResponse: Decodable { ok, results?, traceId?, errorCode? }`
  - `MCPClient.qualityScoreBatch(_ items: [QualityScoreItem], profile: String, maxChars: Int, reasonLanguage: String, timeout: TimeInterval) async throws -> QualityBatchResponse`；内部静态 `qualityBatchBody(...) -> [String: Any]` 供测试
  - 端点 `/api/quality/score_batch`，请求 timeout=`timeout + 30`

**验收**

- [x] 无 `quality` 块的旧配置解码得到 `mode="off"` 与全部默认值；部分字段缺失也使用默认值
- [x] `qualityBatchBody` 输出含 `items/profile/max_chars/reason_language/timeout` 且字段名与 gateway 契约一致
- [x] 响应解码覆盖成功项、部分失败项、顶层 error_code 三种 JSON

**验证**

- 命令：`swift build`
- 命令：`bash scripts/run-tests.sh`
- 期望：构建成功；测试输出含新增 `RSSQualityTests` 且全部通过

**依赖 / 规模**：T4 / S

- [x] 步骤 1：写失败测试，断言配置默认值、请求体字段与三种响应解码
- [x] 步骤 2：运行 `swift build` 与测试，确认失败
- [x] 步骤 3：实现客户端方法/模型、配置结构与默认配置块
- [x] 步骤 4：运行验证命令，确认通过
- [x] 步骤 5：本地验证后标记完成，提交需用户明确授权

## 任务 7：`rss_meta` 提示词与新增 l10n 文案

**文件**

- 新建：`/Users/<user>/Documents/demo-workspace/projects/utility/Sources/Resources/prompts/rss_meta.zh-Hans.md`
- 新建：`/Users/<user>/Documents/demo-workspace/projects/utility/Sources/Resources/prompts/rss_meta.en.md`
- 修改：`/Users/<user>/Documents/demo-workspace/projects/utility/Sources/Resources/zh-Hans.json`
- 修改：`/Users/<user>/Documents/demo-workspace/projects/utility/Sources/Resources/en.json`
- 生成：`L10nKeys.swift` 由 `python3 scripts/gen-l10n.py` 生成，不手改

**接口**

- 消费：`PromptManager`/`RSSPrompt.render` 的 front-matter 约定（对齐 `rss_filter.*.md`）
- 产出：
  - `rss_meta` 提示词：`placeholders: [items_text, source_lang, target_lang]`、`json_keys: [items]`；输入 `[index] 标题 | 来源 | 摘要`；输出严格 JSON `{"items":[{"index":0,"kind":"article|digest","title_translation":""}]}`；覆盖全部条目
  - 新文案键 `rss.filter_score_failed`（中文「质量评分失败」/ 英文对应译文）

**验收**

- [x] 两份提示词 front-matter 与 `rss_filter` 格式一致，占位符与正文一致，且不要求输出 keep/filter
- [x] `gen-l10n.py --check` 与 `check-l10n-contract.py` 通过，`L10nKeys.swift` 含 `filterScoreFailed`

**验证**

- 命令：`python3 scripts/gen-l10n.py --check && python3 scripts/check-l10n-contract.py`
- 期望：两项检查退出 0；`swift build` 成功

**依赖 / 规模**：无 / S

- [x] 步骤 1：按既有格式新增两份提示词并补两份 JSON 文案
- [x] 步骤 2：运行 `python3 scripts/gen-l10n.py` 重新生成访问器
- [x] 步骤 3：运行验证命令，确认通过
- [x] 步骤 4：本地验证后标记完成，提交需用户明确授权

## 任务 8：RSS 质量决策纯函数

**文件**

- 新建：`/Users/<user>/Documents/demo-workspace/projects/utility/Sources/RSS/RSSQualitySelection.swift`
- 测试：`/Users/<user>/Documents/demo-workspace/projects/utility/Tests/UtilityTests/RSSQualitySelectionTests.swift`

**接口**

- 消费：`QualityScoreResult`（任务 6）、`RSSQualityConfig`
- 产出：
  - `enum RSSQualityOutcome: Equatable { case keep; case filter(reason: String) }`
  - `static func outcome(result: QualityScoreResult?, threshold: Int, onError: String, fallbackReason: String) -> RSSQualityOutcome`：`ok && score != nil` 且 `score >= threshold` 保留；否则过滤并用首个非空 reason，缺省用 fallback；评分缺失/失败时 `onError == "keep"` 保留，否则过滤
  - 钳制辅助：`clampedThreshold(0...100)`、`clampedBatchSize(1...50)`、`clampedMaxChars(500...60000)`、`clampedTimeout(10...600)`、`clampedMaxItems(0...1000)`、`chunkRanges(count:size:)`

**验收**

- [x] 边界 `score == threshold` 保留、`threshold - 0.1` 过滤；`score` 缺失且 `ok=false` 按 `onError` 分支
- [x] `reasons` 为空/全空白时回退 `fallbackReason`；越界配置值被钳制
- [x] `chunkRanges(count: 45, size: 20)` 得到 `0..<20`、`20..<40`、`40..<45`

**验证**

- 命令：`swift build && bash scripts/run-tests.sh`
- 期望：构建成功；`RSSQualitySelectionTests` 全部通过

**依赖 / 规模**：T6 / S

- [x] 步骤 1：写失败测试，覆盖阈值边界、onError、fallback、钳制与分块
- [x] 步骤 2：运行验证命令，确认失败
- [x] 步骤 3：实现 `RSSQualitySelection.swift`
- [x] 步骤 4：运行验证命令，确认通过
- [x] 步骤 5：本地验证后标记完成，提交需用户明确授权

## 任务 9：RSSDigestService replace 流水线接入

**文件**

- 修改：`/Users/<user>/Documents/demo-workspace/projects/utility/Sources/RSS/RSSDigestService.swift:4-13,48-145,172-207,210-271,362-412,589-634,675-727,882-890`
- 测试：`/Users/<user>/Documents/demo-workspace/projects/utility/Tests/UtilityTests/RSSQualitySelectionTests.swift`

**接口**

- 消费：`MCPClient.qualityScoreBatch`、`RSSQualitySelection.outcome`/钳制函数、`rss_meta` 提示词、`RSSDailyConfig.quality`、现有 `chatJSON`/`fetchPages`/`expandDigests`/`fetchPages` 失败分类
- 产出：
  - `RSSDigestError.qualityUnavailable`（错误描述英文，退出码沿用失败路径）
  - `classifyEntries(_ items: [RSSItem], cfg:) async -> [Entry]`：按 `filterBatch` 调 `rss_meta`，返回带 `kind`/`titleTranslation` 的条目；失败批次降级为 `article` + 空译名，不中止
  - `scoreEntries(_ entries: [(Entry, String)], cfg:) async -> (results: [Int: QualityScoreResult], responded: Bool, traceId: String)`：按 `clampedBatchSize` 分块；总预算 `clampedTimeout`；仅取前 `maxItems` 条；`reason_language = translationTarget`；分块异常记日志并按缺失结果处理；记录 `[RSS] quality scored=... failed=... trace=...`
  - `selectByQuality(...)`：调用 `outcome`，低分写 `filtered`（原因取评分理由，缺省 `L10n.RSS.filterScoreFailed` 或 `filterNoLongTermValue`），保留项进入摘要
  - 抽取正文抓取与摘要准备共享函数，使 off 路径仍只抓选中项、replace 路径抓取一次并复用正文
  - `run`：`mode != "replace"` 走原 `decide`/`select`；`mode == "replace"` 走「预筛 → classify →（dry-run 返回）→ Clash apply → 展开周刊 → 抓正文 → 分批评分 → 阈值选择 → 摘要/预览/渲染」；全量评分失败且存在可评分正文时抛 `qualityUnavailable`；`dryRun` 返回 `dry-run: unread=... candidates=... mode=replace` 不写归档不标已读
  - 汇总/周刊处理：`kind=digest` 条目本身不进入 `scoreEntries`；沿用 `expandDigests` 抓周刊页并用 `rss_digest` 拆外链（上限 `cfg.maxDigestLinks`、history/seen 去重），每条外链生成独立 `Entry(kind="article")` 与普通候选统一抓正文并逐条评分；周刊页抓取失败或拆不出外链沿用 `filterWeeklyFetchFailed`/`filterWeeklyNoLinks`；不做二级递归拆解；`maxItems` 预算覆盖展开后的全部待评分条目，超限按 `onError` 处理

**验收**

- [x] `mode=off` 时调用顺序、提示词与归档输出保持不变（现有测试通过）
- [x] replace 模式低分项进入已过滤区、高分项进入摘要；部分评分失败按 `onError` 处理；全部失败中止且不写归档/不标已读
- [x] replace 模式不调用 `rss_filter`，不把 title/snippet 作为质量评分输入；周刊本身不评分，拆出的外链逐条评分并按阈值决策；日志含评分计数与 trace_id

**验证**

- 命令：`swift build`
- 命令：`bash scripts/run-tests.sh`
- 期望：构建成功；现有测试与新增 `RSSQualitySelectionTests` 全部通过

**依赖 / 规模**：T6,T7,T8 / M

- [x] 步骤 1：在 `RSSQualitySelectionTests.swift` 补决策/降级相关断言与错误枚举测试
- [x] 步骤 2：运行验证命令，确认失败或缺口
- [x] 步骤 3：重构抓取/摘要共享函数并接入 replace 分支
- [x] 步骤 4：运行验证命令，确认通过
- [x] 步骤 5：本地验证后标记完成，提交需用户明确授权

## 任务 10：文档同步与双仓端到端验证

**文件**

- 修改：`/Users/<user>/Documents/demo-workspace/projects/utility/.claude/docs/architecture/rss.md`
- 修改：`/Users/<user>/Documents/demo-workspace/projects/utility/README.md`、`AGENTS.md`（若配置说明需同步）
- 核对：`agent-gateway/src/agent_gateway/prompts/{zh-Hans,en}/quality_score.md` 与打包副本 `utility/Sources/Gateway/prompts/{zh-Hans,en}/quality_score.md`

**接口**

- 消费：T5 与 T9 产物；现有 `scripts/package-utility.sh` 的提示词复制流程
- 产出：`rss.md` 记录 replace 模式规则（先抓正文、阈值、onError、预算、回滚开关与默认 off）；README/AGENTS 配置同步结论

**验收**

- [x] `rss.md` 新章节包含模式、阈值、失败策略、预算、默认值与回滚方式，且与代码常量一致
- [x] 打包副本与 gateway 源提示词逐字节一致（若副本未生成则记录为打包阶段待验项，不手改副本）
- [x] 双仓全量门禁与隔离验证结果写入状态/证据，未做的 L3 项明确列出而非声称通过

**验证**

- 命令：`cd /Users/<user>/Documents/demo-workspace/projects/agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t . && ruff format --check src tests scripts && ruff check src tests scripts`
- 命令：`cd /Users/<user>/Documents/demo-workspace/projects/utility && swift build && bash scripts/run-tests.sh`
- 端到端：隔离 `HOME` + 临时配置（`rss.daily.quality.mode: replace`、临时 `outputDir`）运行 dry-run；再用真实运行中的 gateway curl `POST /api/quality/score_batch` 样例断言 `trace_id/score/ok`，L3 真实日报由用户开启 replace 后验证
- 期望：上述命令全部退出 0；dry-run 不写归档；REST 样例返回评分字段

**依赖 / 规模**：T5,T9 / S

- [x] 步骤 1：更新 `rss.md` 与 README/AGENTS 配置说明
- [x] 步骤 2：运行双仓全量门禁
- [x] 步骤 3：核对提示词副本哈希
- [x] 步骤 4：执行隔离 dry-run 与 REST 样例验证并记录证据级别
- [x] 步骤 5：标记完成，提交需用户明确授权

## 检查点

- [x] **检查点 A（T1-T3）**：gateway 配置/引擎/服务测试通过；ruff format/check 通过
- [x] **检查点 B（T4-T5）**：REST 三端点与 health 测试通过；`contracts/env.json` 含全部 `QUALITY_*` 且导出稳定；gateway 全量测试通过
- [x] **检查点 C（T6-T9）**：`swift build` 与 `bash scripts/run-tests.sh` 通过；off 路径不变；replace 决策与降级测试通过
- [x] **检查点 D（T10）**：双仓门禁通过；隔离 dry-run 与 REST 样例验证完成；L3 待验项明确
