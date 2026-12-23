# 阶段 1：模块收敛 任务清单

- [x] T1 基线与调用方清单（依赖：无，规模：S）
- [x] T2 拆分 `anchors.py` 关系/召回/嵌入（依赖：T1，规模：M）
- [x] T3 拆分 `anchor_summary.py` 存储/生成/刷新（依赖：T2，规模：M）
- [x] T4 拆分 `server_memory.py` 工具 handler（依赖：T3，规模：M）
- [x] T5 拆分 `server.py` REST handler 与应用装配（依赖：T3、T4，规模：M）
- [x] T6 阶段 review 与修复（依赖：T5，规模：M）
- [x] T7 阶段隔离 L3 smoke（依赖：T6，规模：S）

## 详细任务规格

以 `plan.md` 的 T1-T7 为准；每个任务包含文件、接口、验收、验证命令、依赖与步骤。

## 检查点 A（T1-T5）

- [x] gateway 全量测试、ruff、mypy、overfitting 通过
- [x] 拆分后模块无循环依赖，行数目标有记录
- [x] 外部工具/REST 行为快照一致

## 检查点 B（T6-T7）

- [x] `code_review` 结论与修复记录写入本节下方
- [x] 隔离 L3 smoke 全部检查通过（退出码说明见验证记录）
- [x] 临时环境清理完成

## 验证记录（2026-12-23）

### 拆分与行数（T2-T5）

- `anchors.py` 1770 → 1054 行（拆出 `anchor_facts.py` 199、`anchor_relations.py` 178、`anchor_recall.py` 252、`anchor_embeddings.py` 184）；1054 仍高于 900 目标，原因是保留身份/别名/解析/画像/列表主流程，阶段 2/3 继续收敛。
- `anchor_summary.py`（1182 行）移除并归档到废纸篓，拆为 `anchor_summary_store.py` 590、`anchor_summary_generate.py` 308、`anchor_summary_refresh.py` 309。
- `server_memory.py` 957 → 312 行，拆出 `server_anchor_tools.py` 114、`server_recall_tools.py` 553；共享 `HANDLERS`/`register` 移入 `server_utils.py`。
- `server.py` 1761 → 549 行，拆出 `server_rest_api.py` 957（15 个 REST 端点 + 冷层辅助）、`server_app.py` 310；`server_rest_api.py` 957 高于 900 目标，原因是 15 个端点与快照/重建/维护逻辑集中在单文件，后续按需再拆。
- 基线测试 `tests/test_module_convergence_baseline.py`：工具注册表（24 个静态工具 + 扫描技能）与 `anchor_get`/`anchor_list`/`recall` 响应键集合。

### T1 调用方清单（`project_impact`）

- `anchors.py` 入边 26 个文件：`scripts/{backfill_anchor_summaries,backfill_memory_anchors,migrate_memory_self}`、`src/.../{server_memory,anchor_rejudge,anchor_summary,entities,entity_merge,hot,self_migration}` 及 15 个测试。
- `anchor_summary.py` 入边 8 个文件：`scripts/backfill_anchor_summaries`、`src/.../{server,server_memory,anchor_rejudge,anchors,entities,entity_merge}`、`tests/test_anchor_summary`。
- 以上调用方均已切换到新模块，无兼容 re-export；脚本 `memory_round2_verify.py` 的旧属性引用也已修复。

### 验证命令与结果

- `PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t .`：**1598 tests OK（skipped=1）**（L2）
- `.venv/bin/ruff check src tests scripts`：All checks passed（L1）
- `.venv/bin/ruff format --check src tests scripts`：461 files already formatted（L1）
- `.venv/bin/mypy`：Success: no issues found in 412 source files（L1）
- `python3 scripts/check_overfitting.py`（gateway）：545 files, 0 findings（L1）
- utility `python3 scripts/check-contracts.py`：16 checks ok；`python3 scripts/check-overfitting.py`：556 files, 0 findings（L1）

### T6 独立 review 与修复

独立子 agent 只读审查（diff + 源码），结论「需修改」，4 项发现全部确认并修复：

1. **高**：`server_app.run_server` 丢失 4 个后台调度任务（archive/consolidation/rss/pending_reconcile）→ 已补回 `asyncio.create_task` 调用。
2. **中**：`scripts/memory_round2_verify.py` 引用已移除的 `server_memory.get_hot_memory`/`_handle_recall` → 改用 `runtime_state.get_hot_memory` 与 `server_recall_tools._handle_recall`。
3. **中**：`test_anchor_summary` 一处 patch 目标是 `anchor_summary_generate.generate_summary`，worker 实际绑定 `anchor_summary_refresh.generate_summary` → 改为 patch refresh 模块。
4. **低**：baseline 测试工具数未计入技能工具 → 改为 `24 + len(scan_skills())` 且断言静态工具集合为子集。

修复后复跑：ruff/format/mypy/overfitting 通过，全量 1598 tests OK，utility 契约与过拟合门通过（L1/L2）。

### T7 隔离 L3 smoke

- 环境：临时 `HOME`/`GATEWAY_HOME`/`GATEWAY_CACHE`/`QDRANT_PATH`/`FASTEMBED_CACHE_PATH`、随机端口、合成 v10 `memory_graph.sqlite`、本地 mock OpenAI HTTP 上游；`HF_HUB_OFFLINE=1` 禁止外网；无生产配置与凭据。
- 结果：`/health` 200；`tools/list` 24 个静态工具（含 `anchor_get`/`anchor_list`/`recall`/`catch_up`）；`anchor_get("我")` 返回键 `{ok, anchor, summary_refresh_requested}`，`anchor.name=self`、fact `lives_in 青禾`；`anchor_list` 键 `{anchors, count}`；`recall` 返回基线全部 23 个键且锚点含 `self`；访问触发摘要经 mock LLM 1 次调用后 `summary.status=ok`、`stale=false`、`fact_count=1`。
- 日志：临时 `cache/server.log` 无 `ERROR` 与 `Traceback`；进程收到 SIGTERM 后日志出现 `Application shutdown complete` / `Finished server process`（优雅关闭）。**退出码为 -15**：uvicorn 0.58 在 `capture_signals` 结束时主动 `signal.raise_signal(SIGTERM)` 重抛信号（框架既有行为，非本次拆分的回归）；stderr 中的 fastembed `ERROR` 为离线缺模型时的第三方降级噪声。
- 清理：临时目录由 `TemporaryDirectory` 退出回收；无仓库内测试产物；未触碰生产数据。
- 证据级别：L3（真实进程、HTTP JSON-RPC、mock LLM、日志与退出行为）；上述退出码差异如实记录待用户确认。
