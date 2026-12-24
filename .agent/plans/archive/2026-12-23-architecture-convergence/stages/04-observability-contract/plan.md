# 阶段 4：全渠道可观测性横切契约 实施计划

**目标：** 建立 `contracts/observability.json` 作为全渠道可观测性单一契约，冻结事件名、渠道、字段、受控 trace 字段、隐私策略、追踪关联与错误词表，并由 gateway 导出、utility 校验、Swift 宿主与双仓测试共同防漂移。
**背景：** 现有可观测字段散落在 `contracts/conventions.json.logging.fields`（已定义 10 类事件）、`memory.json.schedules.log_fields`、`proxy.json.response.logging` 与代码字符串中；审计发现遗漏 `token_proxy.log` 43 个 JSON 事件、`quality_score/quality_batch`、`graph.log` 的 `skipped_large/skipped_dir/index_failed`、summarize `error_log` 的 `timestamp/code/message`、`retrieval/*.jsonl` 实际字段、`snapshot` 事件；`schedule_run` logger 未配置导致 `server.log` 0 条、`llm_not_configured` DEBUG 级别不落盘、Swift `[llm]` 字段与 Python 不一致；`first_request_body`/`proxy_http_error_body` 与检索轨迹包含受控内容字段。
**架构：** `core/observability.py` 定义渠道、事件、字段、隐私与追踪规格并生成 `observability.json`；现有 `conventions/proxy/memory` 中 logging 字段由该单一来源派生或做一致性校验；所有 Python/Swift 结构化日志发点引用常量与 helper；utility 校验第 17 契约、跨契约一致性与隐私分层；测试从真实日志捕获逐事件校验。
**技术栈：** Python 3.12、Swift 6.4/AppKit、JSON Schema 风格手工校验、unittest、utility Python 校验脚本、隔离 mock LLM L3。
**计划状态：** 已完成（2026-12-24）
**依据：** 总纲 `../plan.md`；2026-12-23 用户确认按“全渠道统一可观测性契约”扩大范围，并确认 `retrieval/*.jsonl` 的 `query/semantic_query` 与代理 `first_request_body` 提示词正文定义为“仅内部保留的受控 trace 字段”；只读审计证据：`core/conventions.py:717-761`、`services/proxy/*.py`、`services/quality/service.py:185-200,690-704`、`services/graph/{logging_setup,indexer,analysis}.py`、`services/summarize/summary_llm.py:42-50`、`services/memory/schedule_status.py:18,101-115`、`services/retrieval/{trace,pipeline,observe}.py`、`Sources/Core/LLMCallPolicy.swift`。

## 非目标

- 不新增业务配置键、数据库表或日志轮转/保留策略变更；复用 `general.logMaxSize/logBackupCount`、`RETRIEVAL_TRACE/RETRIEVAL_TRACE_DAYS` 与既有 `gateway_log/api_usage/tool_output_log/quality_events` 存储定义。
- 不冻结 Swift `debugLog` 的自由文本诊断行（`[Utility]`/`[Shutdown]`/`[Terminal]` 等）；仅纳入其中的结构化 `[llm]` JSON 事件，其余在契约中明确列为非事件诊断日志。
- 不改变 MCP 工具、REST 响应、业务状态字段含义；不修改 recall 注入策略。
- 不把控制字段暴露到工具/API 响应或新增远程遥测；不触碰生产数据库与配置。
- 不迁移历史已落盘日志文件；新契约只约束新产生事件与解析器。

## 全局约束

- 契约顶层 `contract_version: 1`；导出后 manifest、`utility/Sources/Gateway/observability.json`、校验脚本与生成的 Swift 常量同一次改动同步。
- 普通事件渠道禁止字段（`content,query,facts_text,evidence,prompt,api_key,body_debug,body` 等，T1 以实际字段清单冻结）任何情况下不得出现；受控 trace 字段仅允许出现在契约显式声明的 `internal_trace` 事件与渠道，且只在本地保留、不进入工具/API。
- 日志/错误码/字段名英文；日志正文不含真实私人信息；测试只用合成哨兵；注释单条 ≤80 字。
- 修改契约必须同步运行 gateway 全量测试/ruff/mypy/overfitting 与 utility `run-tests.sh`/契约脚本；阶段末必须独立 `code_review` 与隔离 L3。
- 不保留第二份手写 logging 字段表：`conventions/proxy/memory` 中的字段从 `observability` 派生或由门禁断言一致。

## 复杂度追踪

无。

## 假设

- `observability.json` 为第 17 个契约；契约总数 16→17，manifest、`REQUIRED_CONTRACTS`、utility 副本与 Swift 生成器同步更新；若批准时要求保持 16 契约则改为 `conventions.json.observability` 附节，任务同步调整。
- `gateway_log/api_usage/tool_output_log/quality_events` 继续由 `proxy.json`/`quality.json`/`memory.json` 持有持久化字段定义，`observability.json` 只记录引用并进行一致性校验，不复制字段。
- Swift `debug.log` 的 `[llm]` 事件改名为 `msg` 并补 `timestamp`/`retryable` 等契约字段；Python `llm_not_configured` 调整落盘级别；`schedule_run` 改用 server logger；这些是修正真实断裂而非新增业务能力。
- 受控 trace 字段沿用现有文件与轮转，不新增独立受控文件或配置键；`token_proxy.log` 中的 `first_request_body`/`proxy_http_error_body` 标记为 `internal_trace` 事件，字段受限并由隐私门禁锁定。

## 取舍

| 决策 | 代价 | 什么证据会让我改主意 |
|---|---|---|
| 全渠道单一契约覆盖 Python+Swift 结构化事件与 trace | 契约文件变大、发点改造面覆盖 proxy/graph/quality/summarize/retrieval 多模块 | 若事件数量导致维护成本失控，拆分为 `events` 与 `traces` 两个契约文件但保持单一所有权 |
| 受控 trace 字段允许在显式内部事件中保留 | 隐私边界依赖契约校验，需逐事件字段白名单与测试 | 若出现任何受控字段进入工具/API 或普通事件，立即改为移除/脱敏 |
| 旧 `conventions.proxy.memory` logging 字段由 observability 派生 | 改动生成器与 Swift 生成物，短期 diff 大 | 若外部消费者依赖手写字段形状无法兼容，保留字段但门禁强制与 observability 一致 |
| 只冻结结构化事件，不放宽到自由文本 debug 日志 | 大部分 Swift 诊断仍无事件契约 | 若自由文本也需机器消费，另立日志格式迁移计划 |

## 交付分档

| 阶段 | 范围 | 交付标准 |
|---|---|---|
| MVP | T1-T2 | `observability.json` 导出、17 契约注册、server/LLM/锚点/调度/snapshot 事件接入并真实落盘 |
| 完整版 | T3-T5 | proxy/quality/graph/summarize/retrieval + Swift LLM 对齐，utility 校验与跨契约一致性通过 |
| 增强 | T6-T7 | 全渠道捕获与隐私门禁、独立 review、隔离 L3 日志解析通过 |

## 存储与迁移

| 场景 | 行为 |
|---|---|
| 首次运行（无数据文件） | 无新增数据库表；`observability.json` 只读随包分发；日志文件仍在首次记录时创建 |
| 有旧格式数据 | 不迁移历史日志；新解析器只校验新事件，旧日志保持原样可读 |
| 数据文件解码失败 | 契约 JSON 损坏时 utility 校验失败；运行期日志解析失败仅门禁/测试失败，不阻塞业务 |
| 旧版本程序写回 | 不涉及持久化 schema；旧日志字段保持向后兼容，仅新增/统一事件字段 |
| 旧版本读到新数据 | 旧 utility 不读取第 17 契约，版本同步门拦住 16/17 不一致包；按原日志行格式消费不受影响 |

## 性能与资源预算

| 项 | 上限 | 超限行为 | 超限后续跑与完整性 | 验收基线 |
|---|---|---|---|---|
| 单事件解析/校验 | 目标 ≤1 ms，单测宽松断言 ≤10 ms | 仅测试/门禁失败，不阻塞业务/日志写入 | 修复字段后重跑捕获测试 | 逐事件计时并记录 |
| 日志事件量 | 不新增每请求额外调试事件；仅修复契约声明却未发出的既有事件 | 保持既有轮转与请求频率 | 通过日志轮转/保留策略截断，不丢事件类型定义 | 对比修复前后事件名集合与请求日志量 |
| 受控 trace 字段泄漏 | 普通事件/API/工具中 0 次 | 隐私门禁失败并阻断 | 修复发点字段后重跑全渠道哨兵测试 | 每个普通渠道合成哨兵不出现 |
| 日志轮转/保留 | 沿用 `general.logMaxSize/logBackupCount`（Swift debug.log 同配置）与 `RETRIEVAL_TRACE_DAYS`（默认 14 天） | 超限按现有人为配置轮转/清理 | 历史受控 trace 按日期清理，清单可追溯 | 配置/保留元数据与契约一致 |

## 文件结构

| 文件 | 动作 | 职责 |
|---|---|---|
| `agent-gateway/src/agent_gateway/core/observability.py` | 新建 | 渠道/事件/隐私/trace/错误词表单一来源与校验 helper |
| `agent-gateway/src/agent_gateway/cli/contracts.py` | 修改 | `observability_contract()`、`CONTRACT_FILES`、manifest 17 |
| `agent-gateway/src/agent_gateway/core/conventions.py`、`cli/{memory_contract,proxy_contract}.py` | 修改 | logging/fields 从 observability 派生或一致性引用 |
| `agent-gateway/src/agent_gateway/llm/client.py`、`services/memory/{anchor_summary_store,fact_relevance,schedule_status,snapshot}.py`、`services/mcp/server.py` | 修改 | server/LLM/锚点/调度/快照事件常量、字段与真实落盘 |
| `agent-gateway/src/agent_gateway/services/proxy/*.py` | 修改 | 43 个代理事件常量、受控 trace 字段隐私策略 |
| `agent-gateway/src/agent_gateway/services/quality/service.py`、`services/graph/{logging_setup,indexer,analysis}.py`、`services/summarize/*.py`、`services/retrieval/{trace,pipeline,observe}.py`、`services/mcp/server.py` | 修改 | 质量/图/摘要错误日志/检索轨迹事件接入与字段对齐 |
| `agent-gateway/contracts/observability.json`、`manifest.json` | 新建/导出 | 第 17 契约与清单 |
| `utility/Sources/Core/LLMCallPolicy.swift`、`Sources/Core/OpenAIClient.swift` | 修改 | Swift `[llm]` JSON 字段与 Python 对齐 |
| `utility/Sources/Gateway/observability.json`、`scripts/{contract_checks,check-contracts,gen-contracts}.py`、相关生成 Swift | 新建/修改 | 契约副本、17 契约校验、跨契约一致性 |
| `agent-gateway/tests/test_observability_contract.py`、`utility` 校验测试 | 新建/修改 | 全渠道捕获、隐私门禁、契约篡改与一致性测试 |

## 依赖图

```mermaid
flowchart TD
    T1[契约定义与导出] --> T2[Server/LLM/锚点/调度事件]
    T1 --> T3[代理事件与受控 trace]
    T1 --> T4[质量/图/摘要/检索事件]
    T1 --> T5[Swift LLM 与 utility 同步]
    T2 --> T6[全渠道捕获与隐私门禁]
    T3 --> T6
    T4 --> T6
    T5 --> T6
    T6 --> T7[review 文档与 L3]
```

## 任务

### 任务 T1：定义全渠道可观测性契约与旧契约对齐

**文件**

- 新建：`agent-gateway/src/agent_gateway/core/observability.py`、`agent-gateway/contracts/observability.json`
- 修改：`agent-gateway/src/agent_gateway/cli/contracts.py`、`core/conventions.py`、`cli/memory_contract.py`、`cli/proxy_contract.py`、`contracts/manifest.json`
- 测试：`agent-gateway/tests/test_observability_contract.py`、`tests/test_contracts_sync.py`

**接口**

- 消费：现有事件发点实际字段、`contracts/conventions.json.logging`、`memory.json.schedules.log_fields`、`proxy.json.response.logging`
- 产出：
  - `ChannelSpec(name, path, format, events, rotation, privacy_tier)`、`EventSpec(name, channel, format, marker, required_fields, optional_fields, controlled_fields)`、`PrivacyPolicy`、`TraceSpec`
  - `CHANNELS`、`EVENTS`、`observability_contract() -> dict[str, Any]`、`validate_event(channel, name, fields) -> list[str]`、`event_fields(name) -> tuple[str, ...]`
  - 契约内容：渠道覆盖 `server`、`llm_client`、`token_proxy`（43 个 `msg` 事件含 `internal_trace` 标记）、`quality`（`quality_score/quality_batch`）、`graph`（`graph_indexer/graph_partial_parse/skipped_large/skipped_dir/index_failed`）、`summarize_error`（`error_log` 的 `timestamp/code/message` + 错误词表）、`retrieval_trace`（实际字段含受控 `query/semantic_query/returned/lead`）、`swift_debug_llm`（3 个 Swift LLM 事件）；`privacy.forbidden_fields` + `controlled_trace_fields` 按事件白名单；`trace`（`X-Trace-Id`、`rt_...`、contextvar 来源）；`surfaces_refs`（gateway_log/API 用量/质量事件/调度状态引用现有契约）
  - `conventions.logging.fields`、`memory.schedules.log_fields`、`proxy.response.logging.fields` 由 `observability` 派生或门禁断言一致

**验收**

- [x] `EVENTS`/`CHANNELS` 与 `observability.json` 同源，manifest 含 `observability` 且契约数 17；旧三处 logging 字段无手写漂移
- [x] `validate_event` 可报缺失必需字段、普通事件含禁止字段、受控字段出现在错误事件/渠道；契约内置渠道/事件/字段唯一
- [x] 现有契约导出/校验测试通过，且 `conventions/proxy/memory` 字段与 observability 一致

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_observability_contract tests.test_contracts_sync tests.test_extended_contracts -v`；`.venv/bin/agent-gateway --export-contracts`
- 期望：PASS，`contracts/observability.json` 生成且字段与旧契约对齐

**依赖 / 规模**：无 / L（拆为 T1a 渠道/事件规格与 T1b 旧契约派生/一致性）

- [x] 步骤 1：写渠道/事件/隐私结构失败测试（含 43 代理事件、受控字段、旧字段一致性）
- [x] 步骤 2：实现 `observability.py` 数据结构、校验与契约生成
- [x] 步骤 3：注册第 17 契约并导出，旧 logging 字段改为派生/引用
- [x] 步骤 4：运行契约测试与 ruff/mypy

### 任务 T2：Server、LLM、锚点、调度与快照事件接入

**文件**

- 修改：`agent-gateway/src/agent_gateway/llm/client.py`、`services/memory/anchor_summary_store.py`、`services/memory/fact_relevance.py`、`services/mcp/server.py`、`services/memory/schedule_status.py`、`services/memory/snapshot.py`
- 测试：`tests/test_observability_contract.py`、`tests/test_llm_client_stability.py`、`tests/test_anchor_summary.py`

**接口**

- 消费：T1 的 `EVENTS`/事件常量与 `emit_event` helper
- 产出：上述发点统一事件名与字段；`schedule_run` 经 `setup_logging("server")` 写入 `server.log`；`llm_not_configured` 以可落盘级别输出；`tool_call`/`anchor_summary_refresh`/`anchors_relevance`/`snapshot` 通过契约解析

**验收**

- [x] 7 个事件发点无散落事件名字符串；`schedule_run` 在 `server.log` 实际出现、`llm_not_configured` 在 `llm_client.log` 实际可落盘
- [x] 日志格式与既有测试兼容，必需字段全部出现；普通事件不含受控/敏感字段
- [x] `tool_call`/`anchor_summary_refresh`/`anchors_relevance`/`snapshot` 捕获输出逐字段通过 `validate_event`

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_observability_contract tests.test_llm_client_stability tests.test_anchor_summary tests.test_scheduler_regression -v`；ruff/mypy
- 期望：PASS

**依赖 / 规模**：T1 / M

- [x] 步骤 1：写事件捕获、真实 file handler 落盘与隐私测试
- [x] 步骤 2：替换发点常量并修正 `gateway.schedule` logger 与 `llm_not_configured` 级别
- [x] 步骤 3：补齐 snapshot/锚点/工具字段，保留既有日志文案兼容
- [x] 步骤 4：运行定向测试与静态检查

### 任务 T3：代理事件与受控 trace 字段

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/proxy/{proxy_state,proxy_rewrite,proxy_protocol,proxy_client,proxy_config,proxy_provider,proxy_models,proxy_request_profiles,proxy_claude_classifier,usage_record,usage_extract,usage_resolver,token_proxy}.py`
- 测试：`tests/test_observability_contract.py`、`tests/test_proxy_skill_dedup.py`、新增代理日志隐私测试

**接口**

- 消费：T1 `token_proxy` 渠道 43 个事件规格、受控字段策略
- 产出：所有 `msg` 发点经统一定义/helper；43 个事件均有 schema；普通事件剥离/禁止敏感字段；`first_request_body` 的 `body_debug` 与 `proxy_http_error_body` 的 `body` 仅在 `internal_trace` 事件按受控字段白名单保留；`gateway_log` 字段引用 proxy.json

**验收**

- [x] 43 个代理事件全部纳入契约并真实捕获通过；未知事件名/缺失字段/普通事件含受控字段均失败
- [x] 标准事件日志不出现 `query/content/prompt/body` 等敏感哨兵；受控事件仅在声明字段保留且不进入 API/工具响应
- [x] 原有 proxy/usage/gateway_log 测试通过，日志格式仍为 JSONL

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_observability_contract tests.test_proxy_skill_dedup tests.test_proxy_*.py`；ruff/mypy
- 期望：PASS

**依赖 / 规模**：T1 / L（按 classifier/rewrite/usage 三组拆开执行，合并验收）

- [x] 步骤 1：盘点并对 43 个事件写捕获/隐私失败测试
- [x] 步骤 2：接入事件常量与字段构造，处理受控 trace 字段
- [x] 步骤 3：运行代理定向测试与静态检查
- [x] 步骤 4：确认 `token_proxy.log` 行均为 JSON 且可解析

### 任务 T4：质量、图、摘要错误日志与检索轨迹

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/quality/service.py`、`services/graph/{logging_setup,indexer,analysis}.py`、`services/summarize/summary_llm.py`（及相关错误码调用点）、`services/retrieval/{trace,pipeline,observe}.py`、`services/mcp/server.py`（`_record_web_trace`）
- 测试：`tests/test_observability_contract.py`、`tests/test_quality_service.py`、`tests/test_web_trace.py`、graph/retrieval 测试

**接口**

- 消费：T1 的 `quality`/`graph`/`summarize_error`/`retrieval_trace` 渠道规格
- 产出：`quality_score/quality_batch` 字段统一；graph 全部事件带 `ts` 与统一事件字段；summarize `error_log` 字段 `timestamp/code/message` 与完整错误码词表；retrieval trace 按真实字段与受控字段策略校验（保留 `query/semantic_query/returned/lead` 为内部 trace 字段）；`snapshot` 等已有事件字段与 conventions 对齐

**验收**

- [x] 质量、图、摘要错误、检索轨迹所有声明事件真实捕获并通过契约；graph 每行 JSON 均含 `ts` 且可识别事件
- [x] `error_log` 所有 `write_error_log` 调用点使用已登记 `code`；未知 code 或缺失字段失败
- [x] 检索受控字段只出现在 `retrieval_trace` 渠道；普通事件哨兵不泄漏，trace 保留期/路径元数据与契约一致

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_observability_contract tests.test_quality_service tests.test_web_trace tests.test_graph* tests.test_retrieval* -v`；ruff/mypy
- 期望：PASS

**依赖 / 规模**：T1 / L（图/摘要/检索与质量可并行两部分验收）

- [x] 步骤 1：写各渠道字段/错误码/受控字段捕获测试
- [x] 步骤 2：接入常量与 helper，修正 graph `ts`、summarize code、retrieval 字段
- [x] 步骤 3：运行定向测试与 ruff/mypy
- [x] 步骤 4：核对旧 `conventions.logging.fields` 与实际输出一致

### 任务 T5：Swift `[llm]` 对齐与 utility 契约同步校验

**文件**

- 修改：`utility/Sources/Core/LLMCallPolicy.swift`、`utility/Sources/Core/OpenAIClient.swift`、`utility/Sources/Gateway/observability.json`、`utility/scripts/contract_checks.py`、`utility/scripts/check-contracts.py`、`utility/scripts/gen-contracts.py`（及生成 Swift 的契约脚本）
- 测试：gateway `tests/test_observability_contract.py`、`tests/test_contracts_sync.py`；utility 契约测试/Swift 测试

**接口**

- 消费：gateway 导出的 `observability.json`（及生成的 `conventions/proxy/memory` 字段）
- 产出：`REQUIRED_CONTRACTS` 含 `observability`（17 项）；校验事件唯一、字段非空、隐私策略、渠道/事件引用与旧契约 fields 一致性；Swift `LLMCallLogEvent` 输出 `msg/timestamp/label/kind/attempt/attempts/duration_ms` 及可选 `status/error/delay_ms/retryable`，与 Python LLM 事件统一口径并保留 `[llm]` 标记

**验收**

- [x] `python3 scripts/check-contracts.py` 覆盖 17 契约通过，篡改缺字段/重复事件/隐私违规/旧字段漂移均失败
- [x] `Sources/Gateway/observability.json` 与 gateway 源逐字节一致；Swift `[llm]` 三事件捕获 JSON 通过契约字段校验
- [x] gateway/utility 契约导出与生成检查通过，无手写 JSON 字段副本

**验证**

- 命令：`cd agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_observability_contract tests.test_contracts_sync -v`；`cd utility && python3 scripts/check-contracts.py && python3 scripts/gen-contracts.py --check && bash scripts/run-tests.sh`
- 期望：PASS

**依赖 / 规模**：T1 / M

- [x] 步骤 1：同步副本并更新 `REQUIRED_CONTRACTS` 与契约结构校验
- [x] 步骤 2：写篡改失败测试与旧契约一致性断言
- [x] 步骤 3：Swift LLM 日志字段对齐并补捕获测试
- [x] 步骤 4：运行双仓契约门禁

### 任务 T6：全渠道捕获、字段与隐私门禁测试

**文件**

- 新建/修改：`agent-gateway/tests/test_observability_contract.py`、`tests/test_observability_emitters.py`（如需拆分）、utility 契约测试
- 测试夹具：临时日志目录、捕获 handler、合成敏感哨兵（不写入真实数据）

**接口**

- 消费：`validate_event`、`CHANNELS`/`EVENTS`、真实发点捕获结果
- 产出：逐渠道/逐事件捕获测试；解析真实日志行并按契约校验；隐私哨兵按事件白名单扫描；错误码/状态/追踪 ID 格式门禁；单事件校验计时记录 ≤1 ms 量级（断言 ≤10 ms）

**验收**

- [x] 契约声明的每个事件至少一个真实发点捕获测试通过；未知事件、缺字段、错误渠道、受控字段越界均被捕获
- [x] 每个普通渠道用合成哨兵验证禁止字段不出现；受控字段只在 `retrieval_trace` 与声明的代理 trace 事件出现且不进入 API/工具
- [x] 测试能失败（删除字段/改为错误级别/移除 `ts` 均触发失败），不依赖绝对延迟硬断言；临时目录/后台线程清理完成

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_observability_contract tests.test_observability_emitters -v`；utility `bash scripts/run-tests.sh`
- 期望：PASS，计时输出记录

**依赖 / 规模**：T2、T3、T4、T5 / M

- [x] 步骤 1：写捕获夹具与逐事件契约断言
- [x] 步骤 2：补隐私哨兵、错误码/追踪格式与失败用例
- [x] 步骤 3：运行双仓测试与计时记录
- [x] 步骤 4：确认无测试日志泄漏到生产路径

### 任务 T7：阶段 review、文档与隔离 L3

**文件**

- 修改：`agent-gateway/README*.md`/`CLAUDE.md`、`utility/.claude/docs/architecture/{contracts,memory-brain}.md`、`.claude/CLAUDE.md` 契约列表 16→17、两仓 `.agent/status.md`；修复 review 发现
- 验证脚本：临时目录 + 随机端口 + mock LLM 隔离脚本（不提交）

**接口**

- 消费：T1-T6 产出、真实 MCP server/Token Proxy/mock LLM
- 产出：review 修复记录、隔离 L3 日志捕获与逐事件解析报告

**验收**

- [x] 独立 `code_review` 完成并修复，双仓全量门禁（unittest/ruff/mypy/overfitting、utility run-tests/契约/生成检查）通过
- [x] 隔离 L3：真实服务产生/捕获 server、llm_client、token_proxy、quality、graph、summarize_error、retrieval trace 日志并全部通过契约解析，普通事件无敏感内容；Swift `[llm]` 由宿主测试验证
- [x] 双语文档契约清单/渠道/隐私策略同步为 17 契约与全渠道定义

**验证**

- 命令：双仓全量门禁 + 隔离日志解析脚本；期望：全部 PASS，L3 事件清单完整、无 ERROR/Traceback

**依赖 / 规模**：T6 / M

- [x] 步骤 1：执行独立 review 并逐条验证
- [x] 步骤 2：修复并补回归测试
- [x] 步骤 3：运行双仓全量门禁
- [x] 步骤 4：运行隔离 L3 并记录事件数/耗时/日志清理

## 检查点

### 检查点 D（T1-T5 后）

- [x] 17 契约导出与 utility 校验通过，旧 logging 字段无重复来源
- [x] 全渠道事件与隐私策略定义完成，server/proxy/quality/graph/summarize/retrieval/Swift 发点全部接入
- [x] `schedule_run`/`llm_not_configured` 真实落盘修复，双仓静态与契约测试通过

### 检查点 D2（T6-T7 后）

- [x] 逐事件捕获与隐私门禁通过，测试可失败且计时记录完成
- [x] review 完成并修复，隔离 L3 全渠道日志解析通过

## 未覆盖输入类

| 输入或条件 | 期望行为 | 对应测试任务 |
|---|---|---|
| 普通事件/API/工具出现受控 query/prompt/body | 门禁失败并阻断 | T2/T3/T4/T6 |
| `retrieval_trace` 含 `query/semantic_query` | 仅允许在受控内部 trace 字段，按保留策略落盘 | T1/T4/T6 |
| 未知代理事件名或缺失必需字段 | 解析/门禁失败并给出事件名与字段 | T3/T6 |
| `schedule_run` 或 `llm_not_configured` 未实际落盘 | 测试失败（真实 handler/文件断言） | T2/T6 |
| Swift `[llm]` 字段与 Python 不一致 | 契约校验失败 | T5/T6 |
| 旧 `conventions/proxy/memory` logging 字段被手改漂移 | 使用契约派生值或一致性门禁失败 | T1/T5/T6 |
| 自由文本 `debugLog` 行 | 明确不在事件契约范围，不误报 | T5/T6 |

## 风险与回滚

| 风险 | 影响 | 缓解 | 回滚 |
|---|---|---|---|
| 第 17 契约与旧 logging 字段迁移破坏 utility/Swift 生成 | 打包/校验失败 | 先写契约一致性测试，单源派生并同步生成器 | 反向应用阶段 diff：`git diff HEAD -- <阶段文件> \| git apply -R`；从 manifest/utility 清单移除 observability.json 并恢复旧字段生成提交点 |
| 隐私分层放过敏感内容 | 提示词/正文泄漏到普通日志 | 普通事件 forbidden 字段 + 受控事件白名单 + 哨兵门禁；禁止受控字段进 API/工具 | 回滚对应发点改动，移除受控字段输出并重跑哨兵测试 |
| 发点改造改变日志格式/字段导致既有消费失败 | 诊断/测试回归 | 保留既有 marker/格式，只替换常量与补字段；contract snapshot 测试 | 恢复对应发点文件提交点，保留契约测试失败定位 |
| Swift `event→msg` 等字段调整破坏宿主测试 | utility 测试失败 | 同步改 `LLMCallPolicy`/测试并补契约捕获 | 回滚 Swift 日志结构与对应测试提交点，契约按旧字段不可接受时暂停合并 |
| 日志渠道/事件盘点遗漏 | 漏掉可观测逻辑 | T1 以代码扫描 + 生产日志样本双清单交叉核对；未知事件门禁告警/失败 | 补齐契约与测试后重跑全量门禁 |

## 开放问题

- 无。用户 2026-12-23 已确认：按全渠道统一可观测性契约扩大范围；`retrieval/*.jsonl` 的 `query/semantic_query` 与代理 `first_request_body` 提示词正文定义为仅内部保留的受控 trace 字段。

## 批准记录

- 状态：已批准并完成（2026-12-24，阶段 4）
- 批准人：用户
- 批准时间：2026-12-23（UTC+8；用户确认按全渠道统一可观测性契约扩大范围并回复“开始”）

## 验证记录

- 实现：新增 `core/observability.py` 单一来源与第 17 契约 `contracts/observability.json`；8 渠道、69 事件（server 6、llm_client 4、token_proxy 43、quality 3、graph 8、summarize_error 1、retrieval_trace 1、swift_debug_llm 3），旧 logging 字段派生并导出 `legacy_logging_events`。修复 `schedule_run` logger、`llm_not_configured` 级别、quality JSONL、graph 全 JSONL（新增 marker/parser/internal 事件）、`fact_embedding_backfill` marker 事件；代理 43 事件与受控字段门禁；retrieval trace 内部字段与 API 过滤；Swift `[llm]` 字段与精确 key 校验；utility `check_observability` 跨契约与 Swift 发点校验，新增 5 项篡改回归测试。
- 最终验证：gateway 全量 1659 tests OK（skipped=1）；ruff format/check、mypy 416 files、overfitting 550 files 0 findings、`agent-gateway --check-contracts` 通过；utility `run-tests.sh` 267 tests 0 failures、9/9 checks、overfitting 558 files 0 findings、`check-contracts.py` 17 项、`gen-contracts.py --check` 7 生成器、Swift 267 tests 0 failures 通过。
- 独立 review：首轮 10 项（含受控字段/API 泄漏/quality JSONL/DEBUG 吞事件/Swift 门禁/契约计数等）已修复；第二轮残余修复后第三轮最终只读审查无阻断性发现，但指出 6 项中危与 3 项低危问题（受控事件禁止字段、旧字段删除门禁、ghost 渠道、graph 非 JSON 行、Swift 字段并集、trace request header、surfaces_refs、backfill marker、测试状态污染），均已逐项修复并复跑：新事件/字段契约同步、utility 篡改回归、Swift 精确 key 断言、隔离 L3；第四轮定向复核确认九项均已关闭、无阻断性发现，并补齐 parser logger 初始化顺序、backfill dry-run 事件输出与 tasks 记录位置。
- 隔离 L3（临时 HOME/端口 + mock LLM，脚本不提交）：`ok=true`，捕获 server 2、llm_client 2、token_proxy 6、quality 1、graph 4、summarize_error 1、retrieval_trace 1 条；`GET /api/retrieval/stats` recent 不含受控字段/敏感哨兵；临时环境已清理。
- 验证边界：Swift `[llm]` 为宿主 Swift 测试覆盖（未做真实 app 端到端）；生产环境、真实 app 打包/部署未触碰；未执行提交。
