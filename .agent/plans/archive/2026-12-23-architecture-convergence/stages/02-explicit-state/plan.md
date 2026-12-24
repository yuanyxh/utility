# 阶段 2：锚点摘要刷新状态显式化 实施计划

**目标：** 将锚点摘要刷新的模块级全局可变状态替换为显式 `AnchorSummaryRefreshRuntime` 实例，按 `(db_path, anchor_id, lang)` 隔离，具备可验证的启停、取消、强制刷新与退避过滤语义。
**背景：** `anchor_summary_refresh.py`（阶段 1 从原 `anchor_summary.py` 拆出）仍定义模块级 `_STATE_LOCK/_QUEUED/_INFLIGHT/_FORCE_PENDING/_QUEUE_JOBS/_STATS/_LOOP/_QUEUE/_WORKER_TASK`；去重键仅为 `(anchor_id, lang)`，同进程多库会串扰；`serve()` 只启动 worker，退出依赖 `asyncio.to_thread` 默认 executor 可能被在途 LLM 拖住；退避/未配置场景访问会反复入队空转。
**架构：** 改造 `anchor_summary_refresh.py`，以 `AnchorSummaryRefreshRuntime` 持有锁、队列、inflight、stats、daemon 线程池与生命周期；通过 `contextvars.ContextVar` 绑定当前运行时供深链写入钩子读取，无绑定即 no-op；server 创建并启动运行时、退出显式停止；去重键包含规范化 `db_path`。
**技术栈：** Python 3.12 `asyncio`、`contextvars`、`threading`、SQLite WAL、unittest。
**计划状态：** 已完成（2026-12-23）
**依据：** 总纲 `../plan.md`；`anchor_summary_refresh.py`（阶段 1 拆分后模块级状态与队列/worker 实现）；`server.py` 的 `serve()` 生命周期；`server_anchor_tools.py` 的 `anchor_get`/`anchor_list`；上轮 review 发现 4-7、10。

## 非目标

- 不改变摘要生成算法、提示词、缓存表结构或外部响应字段语义；仅允许为统计新增 `skipped` 队列字段并同步契约。
- 不在本阶段做批量查询优化（阶段 3）。
- 不引入新的配置键；队列上限/并发/退避保持常量 64/2/3600→86400s。
- 不改变 CLI 回填行为（无 loop 时直接同步执行）。

## 全局约束

- `serve()` 退出必须显式停止运行时；停止后无 inflight 残留、无新任务入队。
- 写入钩子（`entities`、`anchor_rejudge`、`promote_entity`、`entity_merge`）不得因刷新失败影响主流程。
- 摘要刷新日志不含事实正文与查询；英文日志字段。
- 契约变化（`api.json` 新增 `queue.skipped`）必须经 gateway 导出并同步 utility 副本与生成物。
- 阶段末必须执行 `code_review` 与隔离 L3 启停/刷新验证。

## 复杂度追踪

无。

## 假设

- 一个 server 进程绑定一个运行时实例，但运行时内部键包含规范化 `db_path`，以支持测试和多库调用。
- 深链写入钩子在 `asyncio.to_thread` 中执行时能继承 handler 的 contextvar（Python 3.12 复制上下文）；若实测不成立，改为显式传 runtime 参数。
- 摘要任务使用运行时自有的 daemon 线程执行，不使用事件循环默认 executor，确保进程退出不被在途 LLM 阻塞。

## 取舍

| 决策 | 代价 | 什么证据会让我改主意 |
|---|---|---|
| contextvar 绑定运行时 | 深度 hook 隐式依赖上下文，调试需看绑定；后台任务需显式包上下文 | 集成测试显示任一真实入口丢失绑定时，改为显式参数 |
| 运行时自带 daemon 线程池 | 需管理线程生命周期与结果回传，不能直接 `to_thread` | 若 daemon 线程与 SQLite 连接不兼容或测试不稳定，改用可取消的异步 HTTP 客户端 |
| 进程级一个 runtime + 键含 db_path | 单进程多库统计共享一个 stats 计数 | 若需要按库独立状态接口，再改为 runtime 注册表按 db_path 索引 |

## 交付分档

| 阶段 | 范围 | 交付标准 |
|---|---|---|
| MVP | T1-T2 | `AnchorSummaryRefreshRuntime` 实现并接入 server，模块全局状态移除 |
| 完整版 | T1-T4 | 多库隔离、force 升级、取消清理、退避/未配置过滤、契约同步与测试完成 |
| 增强 | T5 | review 修复、文档同步与隔离 L3 启停/刷新通过 |

## 存储与迁移

| 场景 | 行为 |
|---|---|
| 首次运行 | 无新持久化数据；`anchor_summaries` 结构保持 v10 |
| 有旧格式数据 | 无需迁移；现有摘要行按原规则判定 stale/backoff |
| 数据文件解码失败 | 沿用摘要读取降级为 `summary=null` 并记 warning |
| 旧版本程序写回 | 无 schema/字段变化，旧版本可读写 |
| 旧版本读到新数据 | 无新持久化字段；API 响应新增 `queue.skipped` 属加字段，旧消费方忽略 |

## 性能与资源预算

| 项 | 上限 | 超限行为 | 超限后续跑与完整性 | 验收基线 |
|---|---|---|---|---|
| 刷新队列 | 64 | 丢弃新任务并记 `dropped`，不阻塞调用方 | 后续写入/访问/CLI `--cursor` 重试 | 现有队满测试 + 多库测试 |
| 并发任务 | 2 | 其余排队等待信号量 | 队列保持 FIFO；停止时丢弃未启动任务 | 运行测试断言最大并行 ≤2 |
| `stop()` 返回 | ≤ 1 s | 不等待在途 LLM 线程 | 进程退出由 daemon 线程保证不被阻塞 | 模拟长阻塞 LLM 的停止测试 |
| 退避窗口 | 3600 s 起，上限 86400 s | 未到点访问不重复入队 | 到点后下一次访问/显式 refresh 重试 | 退避期访问测试断言无新增 queued/enqueued |

## 文件结构

| 文件 | 动作 | 职责 |
|---|---|---|
| `agent-gateway/src/agent_gateway/services/memory/anchor_summary_refresh.py` | 修改 | 刷新运行时、上下文绑定、队列、daemon 执行、状态快照 |
| `agent-gateway/src/agent_gateway/services/memory/anchor_summary_store.py` | 修改 | 读取摘要行并判定 due/backoff/未配置，供访问触发过滤 |
| `agent-gateway/src/agent_gateway/services/mcp/server_app.py` | 修改 | 创建/启停运行时并把上下文绑定到请求与后台任务 |
| `agent-gateway/src/agent_gateway/services/mcp/server_anchor_tools.py` | 修改 | 经当前运行时调度刷新与读取摘要 |
| `agent-gateway/src/agent_gateway/services/memory/{entities,anchor_rejudge,entity_merge}.py` | 修改 | 写入钩子经 contextvar 运行时通知，无运行时 no-op |
| `agent-gateway/contracts/api.json`、utility `Sources/Gateway/api.json` 与生成文件 | 修改/同步 | `GET /api/memory/anchor-summaries` 响应字段补充 `queue.skipped` |
| `agent-gateway/tests/test_anchor_summary.py` | 修改 | 改为 runtime fixture 并覆盖新语义 |

## 依赖图

```mermaid
flowchart TD
    T1[Runtime 类与上下文绑定] --> T2[接入 server 与钩子并移除全局状态]
    T1 --> T3[退避/未配置过滤与状态字段]
    T2 --> T3
    T3 --> T4[多库/取消/force/生命周期测试]
    T4 --> T5[review 修复文档与 L3]
```

## 任务

### 任务 T1：实现 `AnchorSummaryRefreshRuntime`

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/memory/anchor_summary_refresh.py`
- 测试：`agent-gateway/tests/test_anchor_summary.py`

**接口**

- 消费：`anchor_summary_store.summary_view`、`anchor_summary_generate.generate_summary`、`store.connect`
- 产出：
  - `class AnchorSummaryRefreshRuntime(max_queue=64, concurrency=2, lang_provider=prompt_loader.current_lang)`
  - `async def start() -> None`、`async def stop() -> None`
  - `def schedule(anchor_ids, *, lang="", trigger="access", force=False, db_path=None) -> int`
  - `def notify_changed(entity_ids, *, db_path=None) -> None`
  - `def status() -> dict[str, Any]`
  - `def bind_refresh_runtime(runtime) -> ContextManager[None]`、`def current_refresh_runtime() -> AnchorSummaryRefreshRuntime | None`
  - 去重键 `(os.path.abspath(db_path or store.graph_db_path()), anchor_id, resolved_lang)`

**验收**

- [x] 模块无可变全局队列/集合/统计；所有状态在 runtime 实例内
- [x] 队列满、重复、同锚点不同库互不去重、force 升级排队任务
- [x] `stop()` 取消并清理任务，返回 ≤1s；无默认 executor 等待

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_anchor_summary -v`
- 期望：PASS

**依赖 / 规模**：无 / L（拆为 T1a 类骨架与 key/schedule；T1b daemon 执行与 stop）

- [x] 步骤 1：写 runtime 状态与去重 key 的失败测试（含双库）
- [x] 步骤 2：实现 runtime 类、contextvar 绑定与无 loop no-op
- [x] 步骤 3：实现 daemon 线程执行、信号量并发上限、取消清理与 stop
- [x] 步骤 4：运行定向测试与 ruff/mypy 确认通过

### 任务 T2：接入 server、钩子并移除全局状态

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/mcp/server_app.py`、`server.py`、`server_anchor_tools.py`、`services/memory/{entities,anchor_rejudge,entity_merge,anchors}.py`、`scripts/backfill_anchor_summaries.py`（如需引用新模块）
- 测试：`agent-gateway/tests/test_anchor_summary.py`、`tests/test_mcp_server_wiring.py`

**接口**

- 消费：T1 的 `AnchorSummaryRefreshRuntime`/`bind_refresh_runtime`
- 产出：`server_app.run_server()` 创建 runtime、绑定请求上下文、启动与 `finally stop`；`anchors.list_anchors` / handlers 经 `current_refresh_runtime()` 调度

**验收**

- [x] `server.py`/`anchor_summary_refresh.py` 无 `_QUEUED/_INFLIGHT/_STATS/_LOOP/_QUEUE/_WORKER_TASK`
- [x] 写入钩子在有 runtime 上下文时通知、无上下文时 no-op 且不抛异常
- [x] `serve` 正常退出与异常退出均停止 runtime

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_anchor_summary tests.test_mcp_server_wiring -v`
- 期望：PASS

**依赖 / 规模**：T1 / M

- [x] 步骤 1：在 `server_app.py` 生命周期中创建/绑定/停止 runtime
- [x] 步骤 2：替换 handlers 与钩子调用为 runtime/上下文 API
- [x] 步骤 3：更新测试 fixture 并删除旧全局状态
- [x] 步骤 4：运行定向测试确认通过

### 任务 T3：访问触发过滤与状态字段

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/memory/anchor_summary_store.py`、`anchor_summary_refresh.py`、`anchors.py`、`server_anchor_tools.py`
- 契约：`agent-gateway/contracts/api.json`、`agent-gateway/src/agent_gateway/cli/api_contract.py`、`utility/Sources/Gateway/api.json` 与生成物
- 测试：`agent-gateway/tests/test_anchor_summary.py`

**接口**

- 消费：`anchor_summaries` 行 `status/next_retry_at` 与 `llm_client.is_configured()`
- 产出：`due_for_access(anchor_ids, lang, db_path) -> list[str]`；`status()["queue"]["skipped"]`；`GET /api/memory/anchor-summaries` 返回 `queue.skipped`

**验收**

- [x] 退避期内访问不调用 `schedule` 入队，统计 `skipped` 增加且 `completed` 不增加
- [x] LLM 未配置时访问触发不重复入队；显式 `refresh=true` 仍返回 `summary_refresh_requested` 并按 no-op/退避语义处理
- [x] API 契约含 `skipped` 且双仓校验通过

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_anchor_summary tests.test_contracts_export -v`；utility `python3 scripts/check-contracts.py`
- 期望：PASS

**依赖 / 规模**：T1 / M

- [x] 步骤 1：写退避/未配置访问触发的失败测试
- [x] 步骤 2：实现 due 判定并在访问路径过滤，记录 skipped
- [x] 步骤 3：导出契约并同步 utility 副本与生成校验
- [x] 步骤 4：运行双仓定向校验确认通过

### 任务 T4：生命周期、并发与多库隔离测试

**文件**

- 修改：`agent-gateway/tests/test_anchor_summary.py`；必要时新增 `tests/test_anchor_refresh_runtime.py`

**接口**

- 消费：T1-T3 runtime 与 filter
- 产出：覆盖停止、取消、异常重启、daemon 线程不阻塞退出、双库、force 在队列/在途两种时序的完整测试

**验收**

- [x] 模拟 LLM 阻塞 ≥5s 时 `stop()` ≤1s 且后续无新入队
- [x] 双库同锚点各自完成刷新，互不 dedupe
- [x] 原有 worker 测试改写到 runtime 后全部通过

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_anchor_summary tests.test_anchor_refresh_runtime -v`
- 期望：PASS

**依赖 / 规模**：T3 / M

- [x] 步骤 1：写失败测试覆盖 stop 阻塞、双库、force 时序
- [x] 步骤 2：修正实现直到测试通过
- [x] 步骤 3：检查测试无后台线程/临时目录残留
- [x] 步骤 4：运行完整摘要测试确认稳定

### 任务 T5：阶段 review、文档与隔离 L3

**文件**

- 修改：`agent-gateway/.agent/status.md`、`agent-gateway/CLAUDE.md`、`utility/.claude/docs/architecture/{memory-brain,mcp-server}.md`、`utility/.claude/CLAUDE.md`；修复 review 发现
- 验证脚本：临时目录隔离脚本（不提交）

**接口**

- 消费：T1-T4 产出
- 产出：更新后的状态显式化说明、review 记录、隔离 E2E 记录

**验收**

- [x] `code_review` 结论与修复记录完成，全量双仓门禁通过
- [x] 隔离 L3：真实服务启动、写入/访问/显式刷新、状态接口、SIGTERM 后 6s 内退出、日志无错误
- [x] 文档描述 runtime 生命周期与键包含 `db_path`

**验证**

- 命令：gateway 全量 unittest/ruff/mypy/overfitting；utility `run-tests.sh`、`check-contracts.py`；隔离脚本
- 期望：全部 PASS，E2E `ok: true`

**依赖 / 规模**：T4 / M

- [x] 步骤 1：执行 review 并逐条验证
- [x] 步骤 2：修复并补回归测试
- [x] 步骤 3：运行全量双仓门禁
- [x] 步骤 4：运行隔离 L3 并记录退出耗时与日志检查

## 检查点

### 检查点 B（T1-T4 后）

- [x] 全量单测、ruff、mypy、overfitting 通过
- [x] 无模块级刷新状态
- [x] 多库/取消/force/退避测试通过

### 检查点 B2（T5 后）

- [x] review 完成
- [x] 隔离 L3 通过并记录

## 未覆盖输入类

| 输入或条件 | 期望行为 | 对应测试任务 |
|---|---|---|
| 同一锚点不同语言 | 各自独立 key 与缓存 | T1/T4 |
| 队列已满且 force 请求 | 记 dropped，不阻塞调用 | T1/T4 |
| 无事件循环的脚本调用 | no-op，不抛异常 | T2 |
| LLM 未配置时访问 | 不重复入队，状态可观测 | T3 |

## 风险与回滚

| 风险 | 影响 | 缓解 | 回滚 |
|---|---|---|---|
| contextvar 在后台任务丢失 | 写入触发失效 | 启动时显式绑定任务上下文；测试实体钩子与 scheduler 路径 | 反向应用阶段 diff，恢复旧 `on_anchor_facts_changed` |
| daemon 线程结果回调竞态 | 统计/ inflight 错误 | 回调统一经 `call_soon_threadsafe` 且加锁；stop 后忽略迟到结果 | 回滚到 `asyncio.to_thread` 实现提交点 |
| 契约新增 `skipped` 未同步 | utility 校验失败 | 同一次改动导出并同步双仓校验 | 撤回 `api.json` 字段及 utility 副本同步 |

## 开放问题

- 无。

## 批准记录

- 状态：已批准并完成（2026-12-23，阶段 2）
- 批准人：用户
- 批准时间：2026-12-23（UTC+8）
