# 架构收敛与可观测性协议化 总纲计划

**目标：** 在不改变外部工具、REST、配置与数据契约语义的前提下，完成核心记忆模块收敛、刷新状态显式化、性能与一致性清理、可观测性横切契约化和跨仓同步/文档减重。
**背景：** 锚点画像摘要落地后暴露出结构性债务：`anchors.py` 1770 行、`anchor_summary.py` 1182 行、`server.py` 1761 行；`anchor_summary.py` 存在模块级可变队列状态且去重键不含 `db_path`；`anchor_list`/状态统计存在 N+1；跨仓分组、测试断言与文档计数多次靠人工同步；可观测字段分散且无横切契约。
**架构：** 按五个阶段推进：模块按边界拆分且外部语义不变 → 刷新运行时改为显式对象并由上下文绑定 → 批量查询与状态判定收口 → 新增 `contracts/observability.json` 横切契约 → 生成与门禁替代人工同步、文档去重。每个阶段独立完成实现、全量校验、`code_review` 与隔离 L3 端到端验证后再进入下一阶段。
**技术栈：** Python 3.12、Swift/AppKit/SPM、SQLite WAL、MCP 2.x、JSON 契约（`contracts/*.json`）。
**计划状态：** 阶段 1-5 已完成（2026-12-24）
**依据：** 用户 2026-12-23 要求；`.claude/CLAUDE.md`、`.claude/docs/architecture/{memory-brain,mcp-server,contracts}.md`；锚点摘要计划 `agent-gateway/.agent/plans/archive/2026-12-23-anchor-related-summary/`。

## 非目标

- 不新增用户功能、配置键或 UI（用户要求先收敛与清理）。
- 不修改 schema v10，不新增数据库迁移；v10 已部署且有 `pre-v10` 备份机制。
- 不改变 `recall` 注入语义，不让锚点摘要进入 `recall`（既有不变量）。
- 不重写分仓与协议所有权（方向已确认合理）。
- 不做锚点管理界面（用户此前明确不需要）。
- 不触碰生产数据库、不提交、不部署；需提交时另行取得授权。

## 全局约束

- 所有阶段保持既有 `contracts/*.json` 外部字段语义；确需新增字段时同一次改动更新契约、生成物、测试与双语文档。
- 记忆图任何 schema 升级前必须 `VACUUM INTO` 备份；本计划不升级 schema。
- MCP 服务保持 `json_response=False`；`serve` 启动/退出必须显式启停后台 worker。
- 工具/参数/日志/错误码用英文；代码注释与日志不得含事实正文、查询原文或凭据。
- 禁止大段注释（单条不超过 80 字，不得拆分绕过）；禁止硬编码私有路径；只使用合成测试数据。
- 跨仓协议所有权：gateway 定义并导出，utility 只消费与校验；禁止手改 utility 生成文件。
- 每个阶段结束必须：全量 lint/type/overfitting/测试 → `code_review` 并修复 → 隔离 L3 端到端验证 → 更新阶段计划勾选与验证记录。
- 验证命令：gateway `PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t .`、`.venv/bin/ruff check src tests scripts`、`.venv/bin/ruff format --check src tests scripts`、`.venv/bin/mypy`、`python3 scripts/check_overfitting.py`；utility `python3 scripts/check-contracts.py`、`python3 scripts/check-prompts-contract.py`、`python3 scripts/gen-contracts.py --check`、`python3 scripts/gen-l10n.py --check`、`bash scripts/run-tests.sh`、`bash scripts/e2e-settings.sh`、`python3 scripts/check-overfitting.py`。

## 复杂度追踪

无。

## 假设

- 假设模块重排允许内部 import 变化，但 MCP 工具、REST 路由、契约字段与持久化格式保持兼容；若必须改变响应字段，先更新契约并同步 utility 副本。
- 假设可观测性契约作为第 17 个契约 `contracts/observability.json` 新增，并同步 manifest 与 utility 校验；若批准时否决，改为 `contracts/conventions.json` 的 `observability` 附节，任务范围同步收窄。
- 假设阶段 5 的文档减重允许删除重复段落并保留指向权威架构文档/契约的链接，不删除用户可见行为说明。
- 假设生产 1.3.27（v10 schema、`anchor_summaries` 表已建）为基线；本计划只在临时隔离环境验证，不改生产数据。

## 取舍

| 决策 | 代价 | 什么证据会让我改主意 |
|---|---|---|
| 按边界拆分大模块并更新全部调用方，不保留兼容 shim | 短期 import 变更面大，需要同步脚本与测试 | 若拆分后跨模块循环依赖增加或测试回归面不可控，合并回并改为只抽函数 |
| 刷新状态从模块全局改为 `AnchorSummaryRefreshRuntime` 实例 + contextvar 绑定 | 隐式上下文若在后台线程丢失会静默不刷新 | 若 hook 线程无法稳定继承上下文，改为显式传 `runtime` 参数 |
| 新增独立 `observability.json` 横切契约 | 契约数 16→17，utility 校验与 manifest 需同步 | 若 manifest 固定 16 的约束优先于清晰度，合并入 `conventions.json` |
| 方案改动以查询数与行为快照而非绝对毫秒为硬门 | 毫秒延迟受机器影响，只做观测值不阻塞 | 若查询数达标但实际延迟显著退化，再引入同机基线对比 |

## 交付分档

| 阶段 | 范围 | 交付标准 |
|---|---|---|
| MVP | 阶段 1-2 | 模块边界清晰、刷新状态显式且多库隔离，外部行为不变，全量与 L3 通过 |
| 完整版 | 阶段 1-4 | 在 MVP 上完成性能/一致性清理与可观测性横切契约，查询数与日志契约可断言 |
| 增强 | 阶段 5 | 生成/门禁替代人工同步，文档与规则减重且不丢失不变量 |

## 存储与迁移

| 场景 | 行为 |
|---|---|
| 首次运行（无数据文件） | 不新增持久化文件；契约 JSON 随包分发 |
| 有旧格式数据 | 本计划不修改 schema；v10 现有 `pre-v10` 备份语义保持不变 |
| 数据文件解码失败 | 沿用现有 `store.connect` 行为，不新增迁移逻辑 |
| 旧版本程序写回 | 不涉及新表/新列；`anchor_summaries` 结构不变 |
| 旧版本读到新数据 | 无新持久化字段；新增 `observability.json` 仅文件契约，旧 utility 由版本同步门拦住 |

## 性能与资源预算

| 项 | 上限 | 超限行为 | 超限后续跑与完整性 | 验收基线 |
|---|---|---|---|---|
| `anchor_list(limit<=100)` 单次 SQLite 查询 | ≤ 6 次/调用 | 保持现有 limit 截断并返回已有字段 | 调用方按 limit/query 分页复核 | 200 活跃锚点合成库 trace 断言 ≤ 6 次 |
| 状态统计 `db_summary_stats` | ≤ 4 次 SQLite 查询，≤ 50 ms（500 锚点合成库） | 返回已有聚合统计，不逐锚点查询 | CLI `--status` 可重复只读重跑 | 查询数断言 + 合成库计时 |
| `anchor_get` 摘要读取 | ≤ 2 次额外查询（不与 profile 重复） | 摘要读取失败降级 `summary=null` 并记 warning | 下次访问/refresh 重试 | 工具测试断言降级与查询数上限 |
| 刷新队列 | 队列 64、并发 2 | 队满丢弃并记 `dropped`，不阻塞调用方 | 写入钩子、后续访问或 CLI 游标重试 | 现有队列测试 + 多库隔离测试 |
| 单次摘要 LLM 调用 | 走 `llm.timeout`，后台总尝试 ≤ 2 | 失败保留旧摘要并退避 3600→86400s | 到点后下次触发重试；`backfill_anchor_summaries.py --cursor` 续跑 | 现有摘要单测 + 隔离 mock 上游 |
| 可观测日志契约校验 | 单事件校验开销 ≤ 1 ms | 校验失败仅在测试/门禁失败，不影响业务响应 | 修复字段后重跑门禁 | 契约测试与 L3 日志解析通过 |

## 文件结构

| 文件 | 动作 | 职责 |
|---|---|---|
| `agent-gateway/src/agent_gateway/services/memory/anchors.py` | 修改 | 仅保留身份/锚点画像主流程，迁出关系、召回、嵌入 |
| `agent-gateway/src/agent_gateway/services/memory/anchor_relations.py` | 新建 | 关系邻居、3 跳关联画像与共享邻居查询 |
| `agent-gateway/src/agent_gateway/services/memory/anchor_recall.py` | 新建 | recall 锚点注入与裁剪 |
| `agent-gateway/src/agent_gateway/services/memory/anchor_embeddings.py` | 新建 | 锚点/事实嵌入刷新与回填 |
| `agent-gateway/src/agent_gateway/services/memory/anchor_summary_store.py` | 新建 | 摘要快照、delta、解析、缓存读写、批量视图 |
| `agent-gateway/src/agent_gateway/services/memory/anchor_summary_generate.py` | 新建 | 摘要生成流程与 LLM 分块/增量合并 |
| `agent-gateway/src/agent_gateway/services/memory/anchor_summary_refresh.py` | 新建 | `AnchorSummaryRefreshRuntime` 队列/worker/触发/状态 |
| `agent-gateway/src/agent_gateway/services/mcp/server_anchor_tools.py` | 新建 | `anchor_get`/`anchor_list` 工具 handler |
| `agent-gateway/src/agent_gateway/services/mcp/server_recall_tools.py` | 新建 | `recall`/`catch_up` 工具 handler |
| `agent-gateway/src/agent_gateway/services/mcp/server_rest_api.py` | 新建 | `serve` 内的 REST handler 集合 |
| `agent-gateway/src/agent_gateway/services/mcp/server_app.py` | 新建 | 应用装配、后台调度与 uvicorn 生命周期 |
| `agent-gateway/src/agent_gateway/services/mcp/server.py` | 修改 | 保留入口、健康、中间件与最小装配转发 |
| `agent-gateway/src/agent_gateway/core/observability.py` | 新建 | 可观测事件名/必需字段/禁用字段常量与校验辅助 |
| `agent-gateway/contracts/observability.json` | 新建 | 可观测横切契约 |
| `utility/scripts/contract_checks.py`、`utility/scripts/gen-contracts.py` | 修改 | 注册第 17 契约与生成提示词分组 |
| `utility/Sources/Core/PromptCatalog.swift`、`Sources/Resources/*.json` | 修改/生成 | 分组元数据由契约生成，不再手写常量 |
| `utility/scripts/check-doc-contracts.py` | 新建 | 校验文档中的数量与 schema 版本与契约一致 |

## 依赖图

```mermaid
flowchart TD
    S1[阶段 1 模块收敛] --> S2[阶段 2 状态显式化]
    S2 --> S3[阶段 3 性能与一致性]
    S2 --> S4[阶段 4 可观测性契约]
    S3 --> S4
    S4 --> S5[阶段 5 同步与文档收敛]
```

## 阶段计划索引

| 阶段 | 完整计划 | 任务清单 | 范围 | 验收门 |
|---|---|---|---|---|
| 阶段 1 模块收敛 | `stages/01-module-convergence/plan.md` | `stages/01-module-convergence/tasks.md` | 拆分 `anchors.py`、`anchor_summary.py`、`server_memory.py`、`server.py` | 外部行为不变、全量测试、review、L3 隔离 smoke |
| 阶段 2 状态显式化 | `stages/02-explicit-state/plan.md` | `stages/02-explicit-state/tasks.md` | `AnchorSummaryRefreshRuntime`、contextvar、多库键、启停生命周期 | 多库隔离/取消/force/退避测试、review、L3 服务启停 |
| 阶段 3 性能与一致性 | `stages/03-performance-consistency/plan.md` | `stages/03-performance-consistency/tasks.md` | 批量摘要视图、SQL 聚合、共享邻居/解析 helper、查询数门 | trace 查询数达标、行为快照一致、review、L3 大数据集 |
| 阶段 4 可观测性契约 | `stages/04-observability-contract/plan.md` | `stages/04-observability-contract/tasks.md` | 新增 `observability.json`、常量与发点校验、utility 消费校验 | 事件字段/隐私门、review、L3 日志解析 |
| 阶段 5 同步与文档收敛 | `stages/05-sync-docs-convergence/plan.md` | `stages/05-sync-docs-convergence/tasks.md` | 分组生成、文档计数门、`CLAUDE.md` 去重、最终验证 | 零手写分组、文档门通过、review、L3 全链路回归 |

## 检查点

### 检查点 A（阶段 1 后）

- [x] 拆分后全部既有测试、ruff、mypy、overfitting 通过
- [x] `code_review` 结论为可合并或问题已修复复检（4 项发现已修复，全量复跑通过）
- [x] 隔离 L3：MCP 启停、tools/list、`anchor_get`/`anchor_list`/`recall` 响应字段与拆分前一致（退出码说明见阶段 1 tasks.md）

### 检查点 B（阶段 2 后）

- [x] 无模块级可变刷新队列；两个临时数据库在同一进程互不串扰
- [x] 取消/异常/队满/force 升级/退避/未配置场景测试通过
- [x] `code_review` + 隔离 L3：serve 启停无泄漏、状态接口字段正确

### 检查点 C（阶段 3 后）

- [x] `anchor_list`/状态统计/摘要读取查询数门通过
- [x] 共享邻居与解析 helper 无重复实现，行为快照一致
- [x] `code_review` + 隔离 L3：200 锚点合成数据无 N+1

### 检查点 D（阶段 4 后）

- [x] `contracts/observability.json` 导出、manifest、utility 校验全通过
- [x] 日志事件必需字段满足契约，隐私禁用字段/正文不出现
- [x] `code_review` + 隔离 L3：捕获真实日志逐事件解析通过

### 检查点 E（阶段 5 后）

- [x] 提示词分组与契约由生成器产出，文档计数门通过
- [x] `.claude/CLAUDE.md` 去重后不变量无损，双语文档一致
- [x] `code_review` + 隔离 L3 全链路回归通过

## 未覆盖输入类

| 输入或条件 | 期望行为 | 对应阶段/任务 |
|---|---|---|
| 两个不同 `db_path` 同锚点并发刷新 | 各自独立排队与统计，不互相 dedupe | 阶段 2 T2/T4 |
| worker 取消时正在执行 LLM | inflight 清理、不重排已 stop 的任务 | 阶段 2 T1/T4 |
| 退避期重复访问 | 不重复入队、不刷日志、统计不误计 completed | 阶段 2 T3 |
| 200+ 活跃锚点 `anchor_list` | 查询数受控、limit 截断语义不变 | 阶段 3 T1/T2 |
| 损坏/缺失 `anchor_summaries` 行 | 摘要降级为 null，不打断锚点主数据 | 阶段 3 T1/T4 |
| 日志含合成事实正文 | 契约门禁失败并阻断 | 阶段 4 T2/T4 |
| 新增/删除提示词或分组 | 生成器与文档门禁自动发现，不再手改常量 | 阶段 5 T1/T2 |

## 风险与回滚

| 风险 | 影响 | 缓解 | 回滚 |
|---|---|---|---|
| 模块拆分引入循环依赖或漏改调用方 | 服务导入失败或测试回归 | 每步先跑现有单测与 import smoke；按阶段检查点验证 | 反向应用该阶段 diff：`git diff HEAD -- <阶段文件> \| git apply -R`；删除新建模块移入废纸篓并恢复旧 import |
| contextvar 在后台线程/任务丢失 | 写入触发静默不刷新 | 中间件绑定 + 后台任务显式绑定；测试覆盖 to_thread 与调度器路径 | 回滚阶段 2 diff 并恢复模块级 runtime 提交点（保留在版本库） |
| 批量查询改变摘要 stale/预览语义 | 列表状态与工具结果不一致 | 先写行为快照测试再优化；逐字段比对 | 回滚阶段 3 批量函数，恢复逐行 `summary_view` 调用 |
| 新契约导致旧 utility 校验失败 | 打包后启动/校验失败 | 契约与 utility 同版本发布；manifest 与 17 契约同步；双仓测试 | 从 `contracts/` 移除 `observability.json` 并还原 manifest 与 utility 校验提交点 |
| 文档减重丢失关键不变量 | 后续维护按错误约束操作 | 旧条目逐条映射表 + review 检查；保留链接 | 从版本库恢复 `.claude/CLAUDE.md` 与架构文档对应文件 |

## 开放问题

- 无。可观测性契约按假设新增独立文件；若批准时用户选择合并入 `conventions.json`，在阶段 4 启动前修订本计划并记录修订原因。

## 批准记录

- 状态：阶段 1-5 已逐阶段批准并完成（阶段 5 于 2026-12-24 完成）
- 批准人：用户
- 批准时间：2026-12-23（UTC+8；阶段 3 于同日批准并完成；阶段 4 范围修订批准后完成；阶段 5 于 2026-12-24 批准并完成）
