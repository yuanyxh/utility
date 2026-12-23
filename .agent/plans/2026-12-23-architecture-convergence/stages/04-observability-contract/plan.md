# 阶段 4：可观测性横切契约 实施计划

**目标：** 建立 `contracts/observability.json` 横切契约，冻结稳定的事件名、必需字段、词表与隐私禁令，并由 gateway 导出、utility 校验、测试与门禁共同防漂移。
**背景：** 当前可观测字段分散在 `contracts/api.json`、`tools.json`、`runtime.json` 与代码字符串中；`llm_client.log` JSON 事件与 `server.log` 的 `[anchor_summary] refresh`/`tool_call` 仅靠文档和零散测试约束，无统一事件契约；上轮结论已确定可观测性应协议化外部约定而非实现细节。
**架构：** 新增 `core/observability.py` 作为事件定义单一来源，`cli/contracts.py` 导出 `observability.json` 并加入 manifest（第 17 契约）；各发点引用事件常量并保持现有日志格式与字段；utility `contract_checks.py` 与 `check-contracts.py` 校验契约结构、唯一事件名、必需字段与隐私禁令；测试解析真实日志按契约断言。
**技术栈：** Python 3.12、JSON Schema 风格手工校验、unittest、utility Python 校验脚本。
**计划状态：** 待批准
**依据：** 总纲 `../plan.md`；`agent-gateway/src/agent_gateway/llm/client.py` JSON 日志、`services/mcp/server.py` `tool_call` 日志、`services/memory/anchor_summary_store.py` `[anchor_summary] refresh` 日志、`services/memory/fact_relevance.py` `[anchors] relevance` 日志；`utility/scripts/contract_checks.py`。

## 非目标

- 不冻结日志文案/格式（保留 JSON 与 key=value 既有格式），只冻结事件名与必需字段。
- 不协议化内部实现细节：线程池、日志轮转、采样、内部计数器、调试文本。
- 不新增业务配置键；不修改告警/审计语义。
- 不把业务响应中的观测字段复制到新契约（它们仍归 api/tools 契约）。

## 全局约束

- 契约顶层保留 `contract_version: 1`；导出后 manifest、utility 副本与校验脚本同一次改动同步。
- 事件日志不得包含事实正文、记忆正文、查询原文、提示词正文、凭据；隐私禁令写入契约并有测试。
- 日志/错误码英文；既有 `llm_client.log` 字段含义与命名不变。
- 阶段末必须执行 `code_review` 与隔离 L3 日志解析验证。

## 复杂度追踪

无。

## 假设

- 初始纳入契约的事件为稳定且已存在的 7 个：`llm_call_ok`、`llm_call_retry`、`llm_call_failed`、`llm_not_configured`、`anchor_summary_refresh`、`anchors_relevance`、`tool_call`；新增事件必须先改契约与测试。
- 新增独立契约文件（契约总数 16→17）比塞进 `conventions.json` 更清晰；若批准时要求保持 16 个固定，则本阶段改为 `conventions.json.observability` 附节，任务 T1/T3 同步调整。
- utility 只消费并校验契约 JSON，不需要生成 Swift 常量（当前宿主不解析这些日志字段）；若后续宿主需要读取事件字段，再增生成器。

## 取舍

| 决策 | 代价 | 什么证据会让我改主意 |
|---|---|---|
| 冻结事件名与必需字段，不冻结整行文案 | 文案可变但字段稳定，测试需解析字段而非整行匹配 | 若解析器脆弱到维护成本高于收益，改用 JSON 日志统一格式（另立迁移） |
| 新增独立契约文件 | 契约数、manifest、utility 校验清单都要更新 | 保持 16 契约的硬约束优先时并入 `conventions.json` |
| 初始只收 7 个稳定事件 | 其他零散日志仍未覆盖 | 若新增事件频繁漂移，按季度扩展事件清单而不是一次全量冻结 |

## 交付分档

| 阶段 | 范围 | 交付标准 |
|---|---|---|
| MVP | T1-T2 | 契约导出、事件常量与 7 个发点接入 |
| 完整版 | T1-T4 | utility 校验、字段/隐私门禁与文档同步完成 |
| 增强 | T5 | review 修复与隔离 L3 真实日志解析通过 |

## 存储与迁移

| 场景 | 行为 |
|---|---|
| 首次运行 | 契约 JSON 随包分发；无用户数据落盘 |
| 有旧格式数据 | 不适用 |
| 数据文件解码失败 | 不适用；契约是只读资源 |
| 旧版本程序写回 | 不涉及持久化 |
| 旧版本读到新数据 | 新契约缺失时旧 utility 不读取；版本同步门检查 17 契约 |

## 性能与资源预算

| 项 | 上限 | 超限行为 | 超限后续跑与完整性 | 验收基线 |
|---|---|---|---|---|
| 事件字段校验/解析 | ≤ 1 ms/事件 | 仅测试与门禁失败，不阻塞业务 | 修复字段后重跑门禁 | 单测计时断言上限宽松（10ms）只防明显退化 |
| 日志事件数量 | 不新增每请求调试事件 | 保持既有事件频率 | 不适用 | 现有日志量对比 |
| 隐私禁用字段 | 0 个出现在事件日志 | 门禁失败阻断 | 修改发点去掉内容字段 | 合成哨兵不出现在日志 |

## 文件结构

| 文件 | 动作 | 职责 |
|---|---|---|
| `agent-gateway/src/agent_gateway/core/observability.py` | 新建 | 事件定义、必需字段、禁用字段与校验辅助 |
| `agent-gateway/src/agent_gateway/cli/contracts.py` | 修改 | `observability_contract()`、`CONTRACT_FILES`、manifest |
| `agent-gateway/src/agent_gateway/llm/client.py` | 修改 | 引用事件常量与字段集合 |
| `agent-gateway/src/agent_gateway/services/memory/anchor_summary_store.py` | 修改 | `[anchor_summary] refresh` 发点引用常量与必需字段 |
| `agent-gateway/src/agent_gateway/services/memory/fact_relevance.py` | 修改 | `[anchors] relevance` 发点引用常量与必需字段 |
| `agent-gateway/src/agent_gateway/services/mcp/server.py` | 修改 | `tool_call` 发点引用常量与必需字段 |
| `agent-gateway/contracts/observability.json` | 新建 | 第 17 契约导出物 |
| `utility/Sources/Gateway/observability.json` | 同步 | 契约副本 |
| `utility/scripts/contract_checks.py`、`check-contracts.py` | 修改 | 校验新契约与必需字段/禁令 |
| `agent-gateway/tests/test_observability_contract.py`、`utility` 校验测试 | 新建/修改 | 契约与日志门禁测试 |

## 依赖图

```mermaid
flowchart TD
    T1[契约定义与导出] --> T2[事件常量接入各发点]
    T1 --> T3[utility 同步与校验]
    T2 --> T4[字段与隐私门禁测试]
    T3 --> T4
    T4 --> T5[review 文档与 L3 日志解析]
```

## 任务

### 任务 T1：定义并导出可观测性契约

**文件**

- 新建：`agent-gateway/src/agent_gateway/core/observability.py`、`agent-gateway/contracts/observability.json`
- 修改：`agent-gateway/src/agent_gateway/cli/contracts.py`、`agent-gateway/contracts/manifest.json`、`contracts/` 其他由导出产生的时间戳/清单变化（如无则不动）

**接口**

- 消费：现有发点实际字段（T1 步骤先盘点）
- 产出：
  - `EVENTS: tuple[EventSpec, ...]`，`EventSpec(name, format, marker, required_fields, optional_fields, forbidden_fields)`
  - `validate_event(name: str, fields: Mapping[str, Any]) -> list[str]`
  - `observability_contract() -> dict[str, Any]` 顶层含 `contract_version: 1`、`events`、`privacy`

**契约初始内容**

- `llm_call_ok`（json）：`timestamp,msg,label,attempt,attempts,duration_ms`
- `llm_call_retry`（json）：`timestamp,msg,label,attempt,attempts,kind,delay_ms,retryable`
- `llm_call_failed`（json）：`timestamp,msg,label,attempt,attempts,kind,status,error,retryable`
- `llm_not_configured`（json）：`timestamp,msg,label,kind`
- `anchor_summary_refresh`（kv，marker `[anchor_summary] refresh`）：`anchor_id,lang,trigger,result,mode,facts_total,delta_added,delta_changed,delta_removed,chunks,llm_calls,latency_ms,error_code`
- `anchors_relevance`（kv，marker `[anchors] relevance`）：`engine,degraded,facts_total,pool_size,kept,filtered,vector_ready,vector_missing,vector_embedded,rerank_scored,latency_ms`
- `tool_call`（kv，marker `tool_call`）：`name,ok,elapsed_ms,trace_id`
- `privacy.forbidden_fields`: `content,query,facts_text,evidence,prompt,api_key`
- `error_vocabulary`: 现有错误码/状态词表（如 `invalid_response,llm_call_failed,llm_unconfigured,backoff,fresh,anchor_not_found`）

**验收**

- [ ] `EVENTS` 与契约 JSON 由同一来源生成；导出后 manifest 含 `observability` 且契约数 17
- [ ] `validate_event` 对缺失必需字段/禁止字段返回非空错误列表
- [ ] 网关现有契约导出/校验测试通过

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_observability_contract tests.test_contracts_export -v`；`PYTHONPATH=src .venv/bin/agent-gateway --export-contracts`
- 期望：PASS，`contracts/observability.json` 生成

**依赖 / 规模**：无 / M

- [x] 步骤 1：盘点 7 个发点实际字段并记录在测试夹具
- [ ] 步骤 2：实现 `EventSpec`/`validate_event`/`observability_contract`
- [ ] 步骤 3：在 `CONTRACT_FILES` 注册并导出契约
- [ ] 步骤 4：运行契约测试确认通过

### 任务 T2：事件常量接入各发点并保持日志格式

**文件**

- 修改：`llm/client.py`、`anchor_summary_store.py`、`fact_relevance.py`、`server.py`
- 测试：`agent-gateway/tests/test_observability_contract.py`、现有日志测试

**接口**

- 消费：T1 `EVENTS` 与常量子集
- 产出：发点使用统一事件名常量与字段构造 helper；现有日志行可被契约解析器解析

**验收**

- [ ] 7 个事件发点使用 `observability` 常量，无散落事件名字符串
- [ ] 日志格式与既有测试兼容；必需字段全部出现
- [ ] 合成事实/查询哨兵不出现在任何事件日志

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_observability_contract tests.test_anchor_summary tests.test_llm_client -v`
- 期望：PASS

**依赖 / 规模**：T1 / M

- [ ] 步骤 1：写日志字段解析测试与哨兵隐私测试
- [ ] 步骤 2：替换发点事件名并补齐字段
- [ ] 步骤 3：运行相关测试与 ruff/mypy
- [ ] 步骤 4：确认日志格式无破坏

### 任务 T3：utility 同步与契约校验

**文件**

- 修改：`utility/Sources/Gateway/observability.json`、`utility/scripts/contract_checks.py`、`utility/scripts/check-contracts.py`、`utility/scripts/gen-contracts.py`（若需要显式清单）
- 测试：utility 契约校验测试或 `run-tests.sh` 门禁

**接口**

- 消费：gateway 导出 `observability.json`
- 产出：`REQUIRED_CONTRACTS` 含 `observability.json`，校验事件唯一性、必需字段非空、隐私禁用字段列表非空、`contract_version=1`

**验收**

- [ ] `python3 scripts/check-contracts.py` 覆盖 17 契约通过
- [ ] 篡改契约缺字段/重复事件名能失败
- [ ] `Sources/Gateway` 副本与 gateway 源逐字节一致

**验证**

- 命令：`python3 scripts/check-contracts.py`、`python3 scripts/gen-contracts.py --check`、`bash scripts/run-tests.sh`
- 期望：PASS

**依赖 / 规模**：T1 / M

- [ ] 步骤 1：同步契约副本并更新校验清单
- [ ] 步骤 2：实现观测契约结构校验
- [ ] 步骤 3：写篡改失败测试并运行
- [ ] 步骤 4：运行 utility 全量门禁

### 任务 T4：事件字段与隐私门禁测试

**文件**

- 新建/修改：`agent-gateway/tests/test_observability_contract.py`、相关模块日志测试

**接口**

- 消费：`validate_event`、捕获的日志
- 产出：解析 `server.log`/`llm_client.log` 风格的输出并逐事件校验；隐私哨兵扫描

**验收**

- [ ] 每个事件至少一个捕获测试按契约校验通过
- [ ] 缺字段、未知事件、禁止字段均被测试捕获
- [ ] 单事件校验耗时记录 ≤1 ms 量级（断言宽松 ≤10 ms）

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_observability_contract -v`
- 期望：PASS

**依赖 / 规模**：T2、T3 / M

- [ ] 步骤 1：写事件捕获与契约断言
- [ ] 步骤 2：补隐私哨兵失败测试
- [ ] 步骤 3：运行测试与计时记录
- [ ] 步骤 4：确认无测试日志泄漏到生产路径

### 任务 T5：阶段 review、文档与隔离 L3

**文件**

- 修改：`agent-gateway/README*.md`/`CLAUDE.md`、`utility/.claude/docs/architecture/contracts.md`、`.claude/CLAUDE.md` 契约列表（16→17）与 `.agent/status.md`；review 发现修复
- 验证脚本：隔离启动 + mock LLM + 日志捕获脚本（不提交）

**接口**

- 消费：T1-T4 产出、真实 MCP server、临时目录/端口
- 产出：review 记录、L3 日志解析结果

**验收**

- [ ] `code_review` 完成并修复，全量双仓门禁通过
- [ ] 隔离 L3：真实 server 日志中 7 类事件均可被契约解析，无禁用字段与哨兵泄漏
- [ ] 文档契约清单与数量已同步为 17

**验证**

- 命令：双仓全量门禁 + 隔离脚本
- 期望：全部 PASS，L3 日志事件均通过

**依赖 / 规模**：T4 / M

- [ ] 步骤 1：执行 review 并逐条验证
- [ ] 步骤 2：修复并补测试
- [ ] 步骤 3：更新双仓文档与契约清单
- [ ] 步骤 4：运行隔离 L3 日志解析

## 检查点

### 检查点 D（T1-T4 后）

- [ ] 17 契约导出与 utility 校验通过
- [ ] 7 类事件字段门禁与隐私门禁通过
- [ ] 全量测试、ruff、mypy、overfitting 通过

### 检查点 D2（T5 后）

- [ ] review 完成
- [ ] 隔离 L3 日志解析通过

## 未覆盖输入类

| 输入或条件 | 期望行为 | 对应测试任务 |
|---|---|---|
| 日志含事实正文/查询 | 测试与门禁失败 | T2/T4 |
| 缺失新事件必需字段 | 校验返回明确错误 | T1/T4 |
| 契约被篡改重复事件 | utility 校验失败 | T3 |
| 旧契约副本未更新 | `check-contracts.py` 失败 | T3 |

## 风险与回滚

| 风险 | 影响 | 缓解 | 回滚 |
|---|---|---|---|
| 契约过严误伤既有日志 | 测试失败或日志改动面大 | 先盘点真实字段；只约束必需字段不约束文案 | 回滚 `observability.py`/契约导出与 utility 清单改动 |
| 发点改动引入格式变化 | 现有日志测试失败 | 保持输出格式；只替换常量与补齐字段 | 恢复对应发点提交点与测试 |
| utility 增加第 17 契约导致旧包校验失败 | 启动/打包校验失败 | 与 utility 同步修改并全量 `run-tests` | 从 manifest 与 utility 清单移除新契约，恢复 16 契约为准 |

## 开放问题

- 无。

## 批准记录

- 状态：待批准
- 批准人：
- 批准时间：
