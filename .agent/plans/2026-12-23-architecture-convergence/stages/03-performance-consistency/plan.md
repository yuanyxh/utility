# 阶段 3：性能与一致性清理 实施计划

**目标：** 消除锚点列表、摘要状态统计与工具读取中的 N+1 查询，统一重复实现的事实/邻居/解析口径，并以查询数门禁与行为快照保证语义不变。
**背景：** `anchors.list_anchors` 逐行调用 `anchor_summary_store.summary_view`，每个视图新开连接并调用 `anchor_facts.summary_facts` 与 `_prompt_sha256`；`anchor_summary_store.db_summary_stats` 对每个 active 锚点重复 `summary_facts`；`anchors.anchor_profile` 与 `anchor_relations.related_anchor_profiles`/`anchor_neighbors` 各有一套邻居 SQL；`_parse_stored_sections` 与 `parse_summary_sections` 解析口径已出现 bool `edge_id` 差异。
**架构：** 在 store 层增加批读取函数（单连接、批量事实加载、每批一次提示词哈希/模型身份）；列表与状态统计改用批量函数；抽出 `anchor_facts.load_anchor_facts_batch` 与 `anchor_relations.iter_neighbor_edges` 共享；解析统一走同一个 section 规整 helper；用 SQLite trace 计数与字段快照测试锁住结果。
**技术栈：** Python 3.12、SQLite WAL、unittest、`sqlite3.Connection.set_trace_callback`。
**计划状态：** 已完成（2026-12-23）
**依据：** 总纲 `../plan.md`；`anchors.py`（`anchor_profile`/`list_anchors`）、`anchor_facts.py`（`load_anchor_facts`/`summary_facts`）、`anchor_relations.py`（`anchor_neighbors`/`related_anchor_profiles`）、`anchor_summary_store.py`（解析/`summary_view`/`db_summary_stats`/`due_for_access`）；阶段 1-2 已完成；上轮 review 发现 8、10、12、13。

## 非目标

- 不改变工具/接口字段与摘要生成算法；不新增数据库 schema 或索引（若需索引需另立迁移并满足备份约束）。
- 不优化 recall 检索主链路（保留既有检索性能约定）。
- 不改动 `consolidate_scheduler` 的周期任务行为。
- 不删除现有测试断言；只更新为等价或更严格断言。

## 全局约束

- 批量路径必须与单条 `summary_view` 返回字段、stale 判定、预览截断完全一致；变量输出逐字段快照对比。
- 所有 SQLite 查询使用参数绑定，不拼接外部输入；只读路径用只读连接或明确不写。
- 状态接口与列表 handler 的阻塞查询在 `asyncio.to_thread` 中执行。
- 阶段末必须执行 `code_review` 与隔离 L3 大数据集验证。

## 复杂度追踪

无。

## 假设

- 阶段 1-2 已完成模块拆分与显式刷新运行时，批量函数落在 `anchor_summary_store.py` 与 `anchor_facts.py`，调用方与访问触发已改用 runtime/`due_for_access`。
- 200 活跃锚点、约 500 条 fact 的合成库能代表常规规模；查询数门禁以 trace 计数为准，毫秒延迟只作观测记录不作为 CI 硬门。

## 取舍

| 决策 | 代价 | 什么证据会让我改主意 |
|---|---|---|
| 列表一次批量加载摘要与事实，而不是分页逐条 | 内存随 limit 增长（limit ≤100），SQL 更复杂 | 若 100 锚点批量查询内存或耗时反而高于逐条，保留批量但降低 limit 默认值 |
| 状态统计用 SQL 聚合 + Python 分组，不新增数据库索引 | 仍读全部符合条件的边，规模大时变慢 | 若 500 锚点耗时 >50ms 且 trace 显示全表扫描，另立索引迁移计划 |
| 邻居 SQL 抽共享函数但保留两种投影口径 | 多一个参数/投影层 | 若两种口径可统一且调用方测试全过，直接统一为一个投影 |

## 交付分档

| 阶段 | 范围 | 交付标准 |
|---|---|---|
| MVP | T1-T2 | 批量摘要视图与列表接入，查询数显著下降 |
| 完整版 | T1-T4 | 状态统计、共享 helper、解析一致性与查询数回归测试完成 |
| 增强 | T5 | review 修复、文档与隔离 L3 大数据集验证 |

## 存储与迁移

| 场景 | 行为 |
|---|---|
| 首次运行 | 无新增持久化数据 |
| 有旧格式数据 | 沿用 v10 `anchor_summaries`；批量读取不写库 |
| 数据文件解码失败 | 摘要降级为 `None`，列表主字段仍返回 |
| 旧版本程序写回 | 无 schema 变更 |
| 旧版本读到新数据 | 无持久化变化；接口字段不变 |

## 性能与资源预算

| 项 | 上限 | 超限行为 | 超限后续跑与完整性 | 验收基线 |
|---|---|---|---|---|
| `anchor_list(limit=100)` SQLite 查询数 | ≤ 6 次 | limit 截断语义不变，返回已有字段 | 调用方按 query/limit 分页 | trace 回调计数断言 |
| `db_summary_stats` | ≤ 4 次查询，500 锚点 ≤ 50ms | 返回已有聚合统计，不逐锚点兜底 | CLI `--status` 可重复重跑 | trace 计数 + 合成库计时记录 |
| `summary_views` 批量读取 | 1 个连接，≤ 2 次摘要相关查询 + 1 次事实批量查询 | 缺失行降级摘要字段为 null | 下次访问/刷新补算 | trace 计数断言 |
| 列表响应字段数 | 不新增必填字段 | 不适用 | 不适用 | 行为快照对比 |

## 文件结构

| 文件 | 动作 | 职责 |
|---|---|---|
| `agent-gateway/src/agent_gateway/services/memory/anchor_facts.py` | 修改 | 新增 `load_anchor_facts_batch(connection, entity_ids, now_dt)` 与 `summary_facts_batch(anchor_ids, *, db_path)` |
| `agent-gateway/src/agent_gateway/services/memory/anchor_summary_store.py` | 修改 | 新增 `summary_views`、`db_summary_stats` 批量实现、统一 section 规整 helper |
| `agent-gateway/src/agent_gateway/services/memory/anchor_relations.py` | 修改 | 抽出 `iter_neighbor_edges` 共享 SQL |
| `agent-gateway/src/agent_gateway/services/memory/anchors.py` | 修改 | `anchor_profile`/`list_anchors` 使用共享与批量函数 |
| `agent-gateway/src/agent_gateway/services/mcp/server_anchor_tools.py`、`server_rest_api.py` | 修改 | 状态接口 DB 统计移入/保持在 `asyncio.to_thread` |
| `agent-gateway/tests/test_anchor_summary.py`、`tests/test_anchor_related_profiles.py`、新增 `tests/test_anchor_query_budget.py` | 修改/新建 | 行为快照与查询数门 |

## 依赖图

```mermaid
flowchart TD
    T1[批量事实与摘要视图] --> T2[列表与状态统计接入]
    T1 --> T3[共享邻居与解析口径]
    T2 --> T4[查询数与行为快照测试]
    T3 --> T4
    T4 --> T5[review 文档与 L3]
```

## 任务

### 任务 T1：批量事实加载与摘要视图

**文件**

- 修改：`anchor_facts.py`、`anchor_summary_store.py`
- 测试：`agent-gateway/tests/test_anchor_summary.py`

**接口**

- 消费：`store.connect`、`fact_rules.profile_sort_key`、`anchor_summary_store._load_row` 现有列集合
- 产出：
  - `anchor_facts.load_anchor_facts_batch(connection, entity_ids: Iterable[str], now_dt: datetime) -> dict[str, tuple[list[dict[str, Any]], list[str], int, int]]`
  - `anchor_facts.summary_facts_batch(anchor_ids: Iterable[str], *, db_path: str | None = None) -> dict[str, list[dict[str, Any]]]`
  - `anchor_summary_store.summary_views(anchor_ids: Iterable[str], *, lang: str = "", facts_by_anchor: Mapping[str, list[dict[str, Any]]] | None = None, db_path: str | None = None) -> dict[str, dict[str, Any] | None]`

**验收**

- [x] 单连接完成一个批次的摘要行读取、模型身份与提示词哈希计算各一次
- [x] `summary_views` 对每个锚点的返回与单个 `summary_view` 逐字段相等（含 stale/generating 字段）
- [x] 批量事实加载与逐锚点 `summary_facts` 结果相等

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_anchor_summary -v`
- 期望：PASS

**依赖 / 规模**：无 / M

- [x] 步骤 1：写批量 vs 单条等价测试与 trace 计数测试
- [x] 步骤 2：实现批量事实加载与 `summary_views`
- [x] 步骤 3：运行定向测试与 mypy 确认通过
- [x] 步骤 4：确认 `summary_view` 仍可独立使用

### 任务 T2：列表与状态统计接入批量路径

**文件**

- 修改：`anchors.py`（`list_anchors`）、`anchor_summary_store.py`（`db_summary_stats`）、`server_anchor_tools.py`、`server_rest_api.py` 的 `/api/memory/anchor-summaries`
- 测试：`tests/test_anchor_summary.py`、`tests/test_anchor_tools.py`

**接口**

- 消费：T1 的 `summary_views`/`summary_facts_batch`
- 产出：`list_anchors` 一次批量读取并按批量事实结果经当前 runtime `schedule_access` 触发；`db_summary_stats` 用聚合查询；状态接口在 `asyncio.to_thread` 调用统计

**验收**

- [x] `anchor_list(limit<=100)` 查询数 ≤6，响应字段与改造前一致
- [x] `db_summary_stats` 查询数 ≤4，`ok/error/stale/missing/oldest_stale_updated_at` 与逐锚点旧实现一致
- [x] 访问触发只对有合格主语事实且缺失/stale 的锚点入队

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_anchor_summary tests.test_anchor_tools -v`
- 期望：PASS

**依赖 / 规模**：T1 / M

- [x] 步骤 1：写查询数断言测试（trace 回调）
- [x] 步骤 2：接入 `list_anchors` 与 `db_summary_stats`
- [x] 步骤 3：确认状态接口经 `to_thread` 调用批量统计并测阻塞不占事件循环
- [x] 步骤 4：运行测试确认通过

### 任务 T3：共享邻居查询与解析口径

**文件**

- 修改：`anchor_relations.py`、`anchors.py`（`anchor_profile`）、`anchor_summary_store.py`（解析函数）
- 测试：`tests/test_anchor_related_profiles.py`、`tests/test_anchor_summary.py`

**接口**

- 消费：`memory_edges`、`anchors`、`entities` 现有表
- 产出：`iter_neighbor_edges(connection, entity_id, now_dt)` 共享行查询；`anchor_profile` 与 `anchor_neighbors`/`related_anchor_profiles` 基于同一行集做不同投影；`_coerce_sections` 统一生成与存储解析

**验收**

- [x] 邻居查询 SQL 只在 `iter_neighbor_edges` 出现一次
- [x] 存储解析与生成解析对 bool/字符串/越界 edge_id 行为一致，非法条目被丢弃
- [x] 关联画像与 `related` 字段既有测试全部通过

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_anchor_related_profiles tests.test_anchor_summary -v`
- 期望：PASS

**依赖 / 规模**：T1 / M

- [x] 步骤 1：写解析边界与邻居投影等价测试
- [x] 步骤 2：抽取共享 helper 并替换两处实现
- [x] 步骤 3：运行相关测试与 ruff/mypy
- [x] 步骤 4：确认无重复 SQL 残留

### 任务 T4：查询数门禁与行为快照测试

**文件**

- 新建/修改：`agent-gateway/tests/test_anchor_query_budget.py`、现有锚点测试

**接口**

- 消费：SQLite `set_trace_callback`、`store.connect`、合成 v10 库
- 产出：200 活跃锚点/500 事实夹具；查询数断言；字段快照对比

**验收**

- [x] 合成 200 锚点库上 `anchor_list(limit=100)` 查询数 ≤6
- [x] `db_summary_stats` 查询数 ≤4 且字段与旧实现快照一致
- [x] 测试不依赖本机绝对延迟，计时仅记录

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_anchor_query_budget -v`
- 期望：PASS

**依赖 / 规模**：T2、T3 / M

- [x] 步骤 1：构建合成库夹具与 trace 计数器
- [x] 步骤 2：添加慢查询失败断言（查询数超限即失败）
- [x] 步骤 3：运行测试并记录合成库耗时
- [x] 步骤 4：确认临时目录清理

### 任务 T5：阶段 review、文档与隔离 L3

**文件**

- 修改：review 发现的文件、架构文档 `memory-brain.md` 对应性能说明、`.agent/status.md`
- 验证脚本：临时隔离大数据集脚本（不提交）

**接口**

- 消费：T1-T4 产出、真实 MCP server 进程、合成 200 锚点库与 mock LLM
- 产出：review 记录、L3 查询数/状态接口验证记录

**验收**

- [x] `code_review` 结论与修复记录完成，全量双仓门禁通过
- [x] 隔离 L3：200 锚点库上 `anchor_list`、`anchor_get`、`/api/memory/anchor-summaries` 正常且日志无错误
- [x] 记录查询数与耗时基线

**验证**

- 命令：gateway 全量 unittest/ruff/mypy/overfitting；utility `run-tests.sh`；隔离脚本
- 期望：全部 PASS

**依赖 / 规模**：T4 / M

- [x] 步骤 1：执行 review 并逐条验证
- [x] 步骤 2：修复并补回归测试
- [x] 步骤 3：运行双仓全量门禁
- [x] 步骤 4：运行隔离 L3 记录查询数与耗时

## 检查点

### 检查点 C（T1-T4 后）

- [x] 查询数门禁全部通过
- [x] 行为快照无差异
- [x] ruff/mypy/overfitting 通过

### 检查点 C2（T5 后）

- [x] review 完成
- [x] 隔离 L3 大数据集通过

## 未覆盖输入类

| 输入或条件 | 期望行为 | 对应测试任务 |
|---|---|---|
| 空锚点列表 | 返回空汇总，不执行无效批量 SQL | T2 |
| 超大 limit（>100） | 维持 clamp 到 100 | T2/T4 |
| 摘要行损坏 JSON | 视图 sections 为空、stale=true，列表不崩 | T1/T3 |
| 锚点仅作为 fact 的 object | 不触发摘要缺失入队 | T2 |

## 风险与回滚

| 风险 | 影响 | 缓解 | 回滚 |
|---|---|---|---|
| 批量字段与单条不一致 | 摘要状态误报 | 逐字段等价测试；先测试后替换 | 反向应用阶段 3 diff，恢复逐行 `summary_view` 调用 |
| 聚合 SQL 漏算/重算事实 | 状态统计偏差 | 与旧实现同库快照对比；覆盖 error/stale/missing | 回滚 `db_summary_stats` 到旧实现提交点 |
| 共享解析放松校验 | 非法 edge_id 被接受 | bool/字符串/越界用例；保留严格过滤 | 回滚 `_coerce_sections` 并恢复两处独立解析 |

## 开放问题

- 无。

## 批准记录

- 状态：已批准并完成（2026-12-23，阶段 3）
- 批准人：用户
- 批准时间：2026-12-23（UTC+8）

## 验证记录

- 实现：`anchor_facts.py` 批量事实/解析、`anchor_summary_store.py` 批量视图与统计/统一解析、`anchor_relations.py` 共享 `iter_neighbor_edges`、`anchors.py` 批量列表与访问触发、`anchor_summary_refresh.py` 复用 active 查询。
- 测试：新增 `tests/test_anchor_query_budget.py`（200 活跃锚点/500 事实合成库）；定向 69 tests OK；gateway 全量 1624 tests OK（skipped=1）；ruff/format/mypy 414 files/overfitting 547 files 0 findings 通过。
- 查询数基线（trace）：`anchor_list(limit=100)` 4 次（有 stale 触发访问刷新 6 次），`db_summary_stats` 3 次，`summary_views` 3 次（注入事实 1 次），`summary_facts_batch` 2 次；200 锚点合成库计时 `db_summary_stats` ~8 ms、列表 ~16 ms（仅观测）。
- review：独立子 agent 审查发现 2 项应修（非 entity_id token 逐个 `resolve_anchor_row` 导致查询数随 token 增长；批量接口丢弃空 token 键）与 1 项建议（测试模块临时目录导入即创建）已修复并补充别名/空 token 回归测试；复审结论可合并、0 findings。
- 隔离 L3（真实 MCP server + mock LLM + 临时目录 + 合成 v10 200 锚点库）：health、`anchor_list(limit=100)` 29.8 ms、`anchor_get` 7.7 ms、状态接口 11.0 ms 且 db stats `rows=119 ok=99 error=10 stale=99 missing=79`、仅 object 锚点不入队、主语缺失锚点入队并刷新、日志无 ERROR/Traceback 且无隐私标记、SIGTERM 139.5 ms 退出（rc=-15），临时环境已清理。
