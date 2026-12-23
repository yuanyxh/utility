# 阶段 1：核心记忆与服务模块收敛 实施计划

**目标：** 将记忆锚点、摘要与 MCP 服务中职责混杂的大模块按稳定边界拆分，外部工具、REST、契约与持久化语义保持不变。
**背景：** `anchors.py` 1770 行同时包含实体解析、画像、关系 BFS、recall 与嵌入；`anchor_summary.py` 1182 行同时包含存储、生成与刷新队列；`server.py` 的 `serve()` 1084-1757 行内嵌大量 REST handler；`server_memory.py` 957 行混杂 remember/recall/anchor/catch_up/forget。
**架构：** 先建立基线测试与调用方清单，再按无环依赖方向拆出 `anchor_facts.py`、`anchor_relations.py`、`anchor_recall.py`、`anchor_embeddings.py`、`anchor_summary_{store,generate,refresh}.py`、`server_anchor_tools.py`、`server_recall_tools.py`、`server_rest_api.py`、`server_app.py`；不保留兼容 shim，全部调用方同步更新。
**技术栈：** Python 3.12、SQLite、FastMCP/Starlette/uvicorn、unittest。
**计划状态：** 已完成（2026-12-23）
**依据：** 总纲 `../plan.md`；`agent-gateway/src/agent_gateway/services/memory/anchors.py`、`anchor_summary.py`、`services/mcp/{server,server_memory}.py` 行号与 `project_impact` 结果。

## 非目标

- 不改变任何工具/路由/响应字段、数据库 schema、提示词与配置键（用户要求先模块收敛）。
- 不引入兼容性 re-export 文件（`CLAUDE.md` 的架构升级一次到位约束，文档证明）。
- 不优化查询性能、不做并发语义修复（分别属于阶段 3、阶段 2）。
- 不修改生产数据。

## 全局约束

- 拆分后每个新模块无循环 import；服务启动和 `python -c "import agent_gateway.services.mcp.server"` 通过。
- 所有既有 `contracts/*.json` 不变；`test_mcp_tool_schema_parity` 与工具测试必须通过。
- 日志与错误码英文；注释不超过 80 字；不新增硬编码路径。
- 阶段末必须执行 `code_review` 与隔离 L3 smoke。

## 复杂度追踪

无。

## 假设

- 允许内部模块路径变化并同步更新调用方；外部只依赖 MCP 工具/REST/契约 JSON。
- `anchor_profile`/`list_anchors` 保留在 `anchors.py`，关系展开迁入 `anchor_relations.py` 后由 `anchors.py` 薄转发或直接调用（不保留同名 shim；调用方改 import）。
- 若 `server.py` REST handler 提取涉及无法安全分离的闭包状态，允许将其封装为接收显式依赖对象的函数，而不新增全局变量。

## 取舍

| 决策 | 代价 | 什么证据会让我改主意 |
|---|---|---|
| 拆分为 12 个左右模块而不保留 `anchors`/`anchor_summary` 旧路径 re-export | 需要同步更新脚本与测试 import，短期 diff 大 | 若调用方超过 30 个且更新风险高，可先保留窄导出面 |
| 新增 `anchor_facts.py` 承载事实加载与 `summary_facts` | 多一个文件，但消除 anchors 与摘要存储的潜在循环依赖 | 若事实查询无法与锚点画像解耦，则留在 `anchors.py` 并由 store 通过传入 facts 调用 |
| 先纯搬迁不改逻辑 | 不立即解决性能与全局状态 | 任何阶段 1 中发现的缺陷只修 import/依赖，不在本阶段重构语义 |

## 交付分档

| 阶段 | 范围 | 交付标准 |
|---|---|---|
| MVP | T1-T2 | `anchors.py` 拆分完成，全量测试通过 |
| 完整版 | T1-T5 | 锚点、摘要、MCP memory 与 server 全部收敛 |
| 增强 | T6-T7 | review 修复与隔离 L3 smoke 通过 |

## 存储与迁移

| 场景 | 行为 |
|---|---|
| 首次运行 | 不新增持久化数据 |
| 有旧格式数据 | 不涉及 schema 变更，v10 库直接使用 |
| 数据文件解码失败 | 沿用 `store.connect` 既有行为 |
| 旧版本程序写回 | 无新表/列，不受影响 |
| 旧版本读到新数据 | 无新持久化格式，不受影响 |

## 性能与资源预算

| 项 | 上限 | 超限行为 | 超限后续跑与完整性 | 验收基线 |
|---|---|---|---|---|
| 模块 Python 文件行数 | 拆分后 `anchors.py`、`anchor_summary*.py`、`server_memory.py`、`server.py` 目标均 ≤ 900 行 | 超过则记录说明，不阻塞阶段验收 | 阶段 2/3 继续收敛 | `wc -l` 统计 |
| import 启动时间 | 无新增首次启动外部依赖 | 不适用 | 不适用 | server import smoke 通过 |
| 单测总时长 | 不超过拆分前基线 + 30% | 拆分不引入后台任务 | 记录基线对比 | 全量 unittest 耗时对比 |

## 文件结构

| 文件 | 动作 | 职责 |
|---|---|---|
| `agent-gateway/src/agent_gateway/services/memory/anchor_facts.py` | 新建 | 事实加载与 `summary_facts` 共享查询 |
| `agent-gateway/src/agent_gateway/services/memory/anchor_relations.py` | 新建 | 邻居查询与 3 跳只读关联展开 |
| `agent-gateway/src/agent_gateway/services/memory/anchor_recall.py` | 新建 | recall 锚点注入、裁剪与文本拼接 |
| `agent-gateway/src/agent_gateway/services/memory/anchor_embeddings.py` | 新建 | 锚点事实嵌入刷新与回填 |
| `agent-gateway/src/agent_gateway/services/memory/anchors.py` | 修改 | 身份、别名、解析、画像与列表主流程 |
| `agent-gateway/src/agent_gateway/services/memory/anchor_summary_store.py` | 新建 | 快照/delta/解析/缓存行/预览/统计 |
| `agent-gateway/src/agent_gateway/services/memory/anchor_summary_generate.py` | 新建 | 摘要生成与分块增量合并 |
| `agent-gateway/src/agent_gateway/services/memory/anchor_summary_refresh.py` | 新建 | 队列/worker/触发/状态（阶段 2 再对象化） |
| `agent-gateway/src/agent_gateway/services/mcp/server_anchor_tools.py` | 新建 | `anchor_get`/`anchor_list` handler |
| `agent-gateway/src/agent_gateway/services/mcp/server_recall_tools.py` | 新建 | `recall`/`catch_up` handler |
| `agent-gateway/src/agent_gateway/services/mcp/server_rest_api.py` | 新建 | `serve` 内 REST 端点处理函数集合 |
| `agent-gateway/src/agent_gateway/services/mcp/server_app.py` | 新建 | REST 路由装配、mesh、ASGI 与 uvicorn 生命周期 |
| `agent-gateway/src/agent_gateway/services/mcp/server.py` | 修改 | 入口、健康、中间件与 `serve()` 委托 |

## 依赖图

```mermaid
flowchart TD
    T1[基线测试与调用方清单] --> T2[anchors 拆分]
    T1 --> T3[anchor_summary 拆分]
    T2 --> T3
    T1 --> T4[server_memory 拆分]
    T3 --> T4
    T2 --> T5[server 拆分]
    T3 --> T5
    T4 --> T5
    T5 --> T6[review 与修复]
    T6 --> T7[隔离 L3 smoke]
```

## 任务

### 任务 T1：基线与调用方清单

**文件**

- 新建：`agent-gateway/tests/test_module_convergence_baseline.py`
- 参考：`agent-gateway/tests/` 现有锚点、summary、MCP 测试

**接口**

- 消费：`anchors`、`anchor_summary`、`server_memory` 现有公开函数
- 产出：拆分前后一致的行为快照断言与启动 import smoke

**验收**

- [x] 基线测试记录 `anchor_get`/`anchor_list`/`recall` 关键字段与 `tools/list` 工具数
- [x] import smoke 覆盖 `agent_gateway.services.mcp.server`

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_module_convergence_baseline -v`
- 期望：PASS

**依赖 / 规模**：无 / S

- [x] 步骤 1：写基线测试，断言现有字段键集合与工具注册数
- [x] 步骤 2：运行确认通过（作为拆分前基线）
- [x] 步骤 3：用 `project_impact` 记录调用方清单写入本阶段验证记录
- [x] 步骤 4：运行基线测试确认可重复

### 任务 T2：拆分 `anchors.py` 关系、召回与嵌入

**文件**

- 新建：`anchor_facts.py`、`anchor_relations.py`、`anchor_recall.py`、`anchor_embeddings.py`
- 修改：`anchors.py:895-972`、`:975-1134`、`:1388-1605`、`:1644-1770`；调用方 `anchor_summary.py:17,424`、`server_memory.py:61`、`anchor_rejudge.py:14`、`entities.py:31`、`entity_merge.py:916`、`hot.py:93`、`self_migration.py:9`、`scripts/{backfill_memory_anchors,migrate_memory_self,backfill_anchor_summaries,backfill_memory_facts}.py` 及相关测试 import

**接口**

- 消费：`store.connect`、`_json_dict`、`fact_rules.profile_sort_key`、`fact_relevance`
- 产出：`anchor_facts.load_anchor_facts`、`anchor_relations.anchor_neighbors`/`related_anchor_profiles`、`anchor_recall.recall_anchors`/`select_relevant_facts`/`trim_profiles`、`anchor_embeddings.refresh_anchor_embedding`/`backfill_anchor_embeddings`

**验收**

- [x] `anchors.py` 不再定义关系 BFS、recall 与嵌入回填实现
- [x] 所有调用方 import 新模块，无兼容 re-export
- [x] 既有锚点/摘要/召回测试全部通过

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_anchor_recall tests.test_anchor_related_profiles tests.test_anchor_summary tests.test_anchor_embedding -v`，`.venv/bin/ruff check src tests scripts`，`.venv/bin/mypy`
- 期望：PASS，0 错误

**依赖 / 规模**：T1 / M

- [x] 步骤 1：先移动函数体到新模块并修正 import，保持逻辑逐字等价
- [x] 步骤 2：更新全部调用方，运行定向测试确认失败点已消除
- [x] 步骤 3：运行 ruff/mypy 与相关测试确认通过
- [x] 步骤 4：记录拆分前后 `anchors.py` 行数

### 任务 T3：拆分 `anchor_summary.py` 存储、生成与刷新

**文件**

- 新建：`anchor_summary_store.py`、`anchor_summary_generate.py`、`anchor_summary_refresh.py`
- 修改：`anchor_summary.py` 移除对应实现；`anchors.py:1341,1399` 的延迟 import 与调用；`server_memory.py:579-630`；`scripts/backfill_anchor_summaries.py:11`；`entities.py:51`、`anchor_rejudge.py:512`、`entity_merge.py:922`、`server.py:75`、`tests/test_anchor_summary.py`

**接口**

- 消费：`anchor_facts.summary_facts`、`prompt_loader`、`llm_client`、`store.connect`
- 产出：store 模块导出 `summary_facts`/`facts_snapshot`/`facts_hash`/`delta_snapshot`/`prune_sections`/`parse_summary_sections`/`merge_incremental`/`summary_view`/`preview_text`/`db_summary_stats`；generate 模块导出 `generate_summary`；refresh 模块导出 `schedule_refresh`/`start_refresh_worker`/`stop_refresh_worker`/`on_anchor_facts_changed`/`refresh_status_snapshot`/`_active_anchor_ids`

**验收**

- [x] 原 `anchor_summary.py` 删除或仅保留待阶段 2 处理的入口（无重复实现）
- [x] `tests/test_anchor_summary.py` 现有 27 用例全部通过且无跳过
- [x] `scripts/backfill_anchor_summaries.py --status` 在临时库仍可运行

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_anchor_summary -v`
- 期望：27 tests OK

**依赖 / 规模**：T2 / M

- [x] 步骤 1：按 AST 块搬迁存储/生成/刷新逻辑，修正 `anchor_facts` 依赖
- [x] 步骤 2：更新 import 与测试 patch 路径
- [x] 步骤 3：运行摘要测试、ruff、mypy 确认通过
- [x] 步骤 4：运行回填 CLI 状态 dry-run 确认只读

### 任务 T4：拆分 `server_memory.py` 工具 handler

**文件**

- 新建：`server_anchor_tools.py`、`server_recall_tools.py`
- 修改：`server_memory.py:278-551`、`:555-648`、`:772-913`；`server.py` 或 `server_tools.py` 注册处增加新模块 import；`tests/test_anchor_summary.py`、`tests/test_anchor_tools.py`、`tests/test_mcp_tool_schema_parity.py` 的 patch 路径

**接口**

- 消费：`server_tools.register` 装饰器、`memory_anchors`、摘要 store/refresh、recall pipeline
- 产出：新模块导入即完成工具注册，注册名与参数 schema 不变

**验收**

- [x] `tools/list` 工具数、名称、schema 与拆分前完全一致
- [x] anchor/recall/catch_up 工具测试通过
- [x] `server_memory.py` 仅保留 remember/remember_batch/forget/processed 等通用记忆 handler

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_anchor_tools tests.test_anchor_summary tests.test_mcp_tool_schema_parity -v`
- 期望：PASS

**依赖 / 规模**：T3 / M

- [x] 步骤 1：写或运行工具 schema 快照测试
- [x] 步骤 2：移动 handler 到新模块并在启动处 import
- [x] 步骤 3：更新测试 patch 目标并运行定向测试
- [x] 步骤 4：确认注册数不变

### 任务 T5：拆分 `server.py` 的 REST handler 与应用装配

**文件**

- 新建：`server_rest_api.py`、`server_app.py`
- 修改：`server.py:1084-1757`；保留 `main()`、`health_check`、`build_asgi`、`_dispatch_tool` 及中间件引用；测试 `tests/test_mcp_server_wiring.py`、`tests/test_rest_*.py`、`tests/test_anchor_summary.py`

**接口**

- 消费：`SERVER_REST_ROUTE_SPECS`、`mcp` 实例、`archive_scheduler`/`consolidation_scheduler`/`pending_reconcile_scheduler`
- 产出：`server_rest_api.build_rest_endpoints() -> dict[str, Callable[..., Any]]`；`server_app.run_server() -> None`；`serve()` 调用 `run_server()` 并保留 refresh worker 启停

**验收**

- [x] `serve()` 不再内嵌 REST handler 与 uvicorn 配置细节
- [x] REST 路由响应字段与既有测试一致，`/health` 与 `/mcp` 正常
- [x] 启动调度任务与 `anchor_summary` 启停行为不变

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_mcp_server_wiring tests.test_anchor_summary -v`，并执行 `python -c "from agent_gateway.services.mcp.server import main"`
- 期望：PASS，无 import 错误

**依赖 / 规模**：T3、T4 / M

- [x] 步骤 1：提取 REST handler 为显式函数并收集到 endpoints 映射
- [x] 步骤 2：提取应用装配与 uvicorn 生命周期到 `server_app.py`
- [x] 步骤 3：更新测试引用并运行定向测试与 import smoke
- [x] 步骤 4：确认 `serve()` 行数降至生命周期编排规模

### 任务 T6：阶段 review 与修复

**文件**

- 修改：本阶段发现的缺陷文件与测试

**接口**

- 消费：阶段 T1-T5 产出
- 产出：review 发现清单与修复记录

**验收**

- [x] 调用 `code_review` 给出结论，所有阻断/应修问题修复或有据降级
- [x] 修复后全量 gateway 与 utility 门禁通过

**验证**

- 命令：gateway 全量 unittest + ruff + mypy + `check_overfitting.py`；utility `run-tests.sh` + `check-contracts.py`
- 期望：0 失败

**依赖 / 规模**：T5 / M

- [x] 步骤 1：执行 review 并逐条验证发现
- [x] 步骤 2：为确认缺陷补回归测试
- [x] 步骤 3：修复后复跑全量验证
- [x] 步骤 4：把结论与证据写入 `tasks.md`

### 任务 T7：阶段隔离 L3 smoke

**文件**

- 复用：临时目录隔离脚本（不写入仓库）

**接口**

- 消费：真实 MCP server 进程、临时 `GATEWAY_HOME`/`GATEWAY_CACHE`/`QDRANT_PATH`、合成 SQLite 与 mock LLM
- 产出：启动、tools/list、`anchor_get`/`anchor_list`/`recall`、关停检查记录

**验收**

- [x] 工具列表与响应字段与基线快照一致
- [x] server 启停优雅关闭、日志无 ERROR/Traceback（退出码 -15 为 uvicorn 0.58 信号重抛，见 tasks.md 验证记录）
- [x] 测试只使用临时目录并在结束清理

**验证**

- 命令：阶段隔离脚本（临时 HOME/端口/合成库）
- 期望：`ok: true`，所有检查项通过

**依赖 / 规模**：T6 / S

- [x] 步骤 1：准备合成 v10 库与 mock LLM
- [x] 步骤 2：启动服务调用 `anchor_get`/`anchor_list`/`recall`
- [x] 步骤 3：终止进程并检查日志与退出码
- [x] 步骤 4：清理临时目录（移入废纸篓或临时目录上下文回收）

## 检查点

### 检查点 A（T1-T5 后）

- [x] 拆分后全量 unittest、ruff、mypy、overfitting 通过
- [x] `anchors.py`、`anchor_summary*.py`、`server_memory.py`、`server.py` 行数目标达标或记录解释
- [x] import 图无循环

### 检查点 B（T6-T7 后）

- [x] review 结论与修复记录完成
- [x] 隔离 L3 smoke 通过

## 未覆盖输入类

| 输入或条件 | 期望行为 | 对应测试任务 |
|---|---|---|
| 空查询 `anchor_list` | 与拆分前相同返回 | T7 |
| 缺失锚点 `anchor_get` | 保持 `anchor_not_found` | T4 |
| 测试 patch 旧模块路径 | 更新到新模块，无静默失效 | T3/T4 |

## 风险与回滚

| 风险 | 影响 | 缓解 | 回滚 |
|---|---|---|---|
| 拆分产生循环 import | 服务无法启动 | 依赖方向固定 facts→relations→profile→summary，禁止反向 import；T1 import smoke | 反向应用本阶段 diff：`git diff HEAD -- <本阶段文件> \| git apply -R`；新增模块移入废纸篓并恢复旧文件 |
| 测试 patch 目标未同步 | 测试误通过或失败 | 全量跑测试并搜索 patch 字符串（用 `project_lookup`/项目工具） | 同阶段回滚 |
| REST handler 闭包状态丢失 | 路由行为变化 | 显式依赖对象传参，不新增全局；T5 对比测试 | 从版本库恢复 `server.py` 并移除新文件 |

## 开放问题

- 无。

## 批准记录

- 状态：已批准并完成（2026-12-23，阶段 1）
- 批准人：用户
- 批准时间：2026-12-23（UTC+8）
