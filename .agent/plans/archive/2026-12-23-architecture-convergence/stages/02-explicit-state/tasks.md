# 阶段 2：状态显式化 任务清单

- [x] T1 实现 `AnchorSummaryRefreshRuntime`（依赖：无，规模：L，拆 T1a/T1b）
- [x] T1a runtime 状态、去重 key、contextvar（依赖：无，规模：M）
- [x] T1b daemon 线程执行、并发、停止与取消清理（依赖：T1a，规模：M）
- [x] T2 接入 server/钩子并移除全局状态（依赖：T1，规模：M）
- [x] T3 访问触发过滤与 `queue.skipped` 状态字段 + 契约同步（依赖：T1，规模：M）
- [x] T4 生命周期、并发与多库隔离测试（依赖：T3，规模：M）
- [x] T5 阶段 review、文档与隔离 L3（依赖：T4，规模：M）

## 详细任务规格

以 `plan.md` 的 T1-T5 为准；每个任务包含文件、接口、验收、验证命令、依赖与步骤。

## 检查点 B（T1-T4）

- [x] gateway 全量测试、ruff、mypy、overfitting 通过
- [x] 无模块级可变刷新状态
- [x] 双库、取消、force、退避与未配置测试通过

## 检查点 B2（T5）

- [x] `code_review` 结论与修复记录写入本节下方
- [x] 隔离 L3 启停、刷新、状态接口、日志检查通过
- [x] 退出耗时 ≤ 6s 已实测记录


## 验证记录

- 实现：`AnchorSummaryRefreshRuntime` 取代模块级全局队列/状态，去重键 `(abspath(db_path or graph_db_path()), anchor_id, lang)`；contextvar 绑定 ASGI 请求与后台任务，写入钩子无运行时 no-op；daemon 线程执行、`stop()` ≤1s 取消 worker 并忽略迟到结果；`due_for_access` 过滤退避与 LLM 未配置，访问触发 `schedule_access` 计入 `queue.skipped`；`server_app.run_server` 创建/绑定/启停运行时；`api.json`、utility `Sources/Gateway/api.json` 与生成源同步 `queue.skipped`。
- 独立 review（子 agent，L2）：1 条应修——`archive.py` 的 `run_archive_sync` 使用默认 executor 丢失 contextvar，归档触发摘要写入通知静默 no-op；已改为 `asyncio.to_thread` 并补 `test_archive_sync_preserves_runtime_context`，同时补强 `test_stop_clears_queued_and_inflight`。其余项无新增缺陷。
- 验证：gateway 全量 unittest `1615 tests OK（skipped=1）`；`ruff check` 通过、`ruff format --check` 通过；`mypy` 413 source files 0 issues；`check_overfitting.py` gateway 546 files 0 findings；utility `run-tests.sh` 266 tests 0 failures（9/9 checks）、`check-contracts.py` 16 项 ok、`check-overfitting.py` 556 files 0 findings；`tests/test_anchor_refresh_runtime.py` 覆盖停启、取消/迟到结果、双库隔离、force 队列/在途升级、退避/未配置访问过滤、状态接口与契约字段。
- 隔离 L3（临时 HOME/GATEWAY_HOME/GATEWAY_CACHE/QDRANT_PATH/FASTEMBED_CACHE_PATH、随机端口、合成 v10 库、mock LLM 上游、HF_HUB_OFFLINE=1）：`/health` ok；`GET /api/memory/anchor-summaries` 含 `queue.skipped`；退避锚点 `anchor_get` 不调用 LLM 且 `skipped=1`；`self` 访问触发后台摘要（mock LLM 1 次）`status=ok/stale=false`；显式 `refresh=true` 返回 `summary_refresh_requested=true` 并触发第 2 次 LLM 调用，`completed=2`；SIGTERM 后 0.149s 退出（退出码 -15 为 uvicorn 0.58 信号重抛），`cache/server.log` 无 ERROR/Traceback；临时目录自动回收。
