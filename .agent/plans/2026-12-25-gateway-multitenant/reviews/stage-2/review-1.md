# 阶段 2 Review 1（数据面与分层）与复核

日期：2026-12-25 UTC+8；范围：`agent-gateway` 阶段 2 T12-T14（分层沉淀、规则沉淀、神经网、进程状态与缓存）。复核方式：实现者在代码冻结后按数据隔离与分层维度逐项复核，并用全量测试与实跑交叉验证；当前环境未启用独立子代理，存在确认偏差风险。

## 阻断项

| # | 发现 | 修复 | 复核证据 |
| --- | --- | --- | --- |
| R1-1 | promotion 复制节点时 metadata 仍保留源 scope，目标检索会被旧 scope 元数据隐藏 | 复制时覆盖 `metadata.owner_scope_id/visibility_scope_id/scope_id` 为目标 scope | `test_promotion_copies_node_edge_and_audit` 通过 |
| R1-2 | `promote_network_edge` 未校验神经元归属 scope，冲突更新未写 network/scope/cross_scope，且未发 promotion 完成事件 | 校验两神经元 `scope_id` 分别为源/目标 scope；ON CONFLICT 更新网络/scope/cross_scope；写入成功后发 `promotion_completed` | `test_promotion_creates_cross_scope_synapse`、`test_promotion_requires_neurons_in_their_scopes` 通过 |
| R1-3 | 跨层 synapse 的 `network_id` 依赖神经元 id 排序：不交换时写源网络、交换时写目标网络，与 `scope_id=target` 不一致 | 统一解析为目标的 `target_network_id` 或目标神经元网络，再写行 | `test_promotion_creates_cross_scope_synapse` 断言 `network_id=ns_dept.network_id` 通过 |
| R1-4 | `migrate_network` 不同 scope 相同 episode_id 会复用同一 neuron id 并互相抢占成员 | 非 `default/local` scope 的 episode neuron id 加 `<scope_id>:` 前缀 | `test_migrate_network_groups_only_scope_and_resumes_with_cursor` 通过 |
| R1-5 | 跨 scope 突触只判断 `cross_scope=1`，未验证目标 scope 可读即可泄漏 | 新增 `_cross_scope_filter`，限定 `scope_id IN readable_scope_ids`，未知 filter 时保持兼容 | `test_cross_scope_edge_visible_only_with_readable_target_scope` 通过 |
| R1-6 | `notes_dir` legacy 迁移用 `os.rename(base, base/scopes/<scope>)` 因目标位于源目录内失败 | 创建 scoped 目录后逐项移动除 `scopes` 外的子项 | `test_notes_dir_scope_isolated_and_migrates_legacy` 通过 |
| R1-7 | consolidation 活跃节点/摘要成员过滤缺失，跨 scope supersede 未显式拒绝 | 增加 scope guard、`_scope_guard` 与过滤条件；跨 scope supersede 记 `cross_scope_denied` 并拒绝 | `test_active_hot_and_summary_nodes_are_scoped`、`test_cross_scope_supersede_is_rejected`、暴力测试通过 |

## 应修项

| # | 发现 | 修复 | 复核证据 |
| --- | --- | --- | --- |
| R1-8 | 规则沉淀层级写死五个，无法按 `memory.scopes` 动态配置且缺少来源 scope/版本 | 新增 `RuleLevel`、配置/scope 表派生、过滤解析与 `source_scope/version` 输出 | `test_rules_levels_follow_config_and_keep_source_version` 通过 |
| R1-9 | `run_daily` 未绑定调用方指定 scope，可能读写当前线程默认范围 | 增加 scope 参数与绑定包装，写入目标 scope 摘要 | `test_run_daily_binds_requested_scope`、`test_compress_writes_summary_in_target_scope` 通过 |
| R1-10 | 进程级缓存（embedder 查询、提示词、同义词、质量统计、trace、graph index）未带 tenant/scope，存在串用与无界增长 | 缓存键纳入 tenant/scope 或网络；分桶 LRU 上限 128；质量/追踪按主体过滤；质量事件补 tenant/scope 回退 | `test_process_state_isolation` 9 用例、`test_stage2_layers_runtime` 6 用例通过 |

## 复核结论

阻断项与应修项全部关闭。复核后执行：

```bash
cd agent-gateway
.venv/bin/ruff format --check src tests scripts
.venv/bin/ruff check src tests scripts
.venv/bin/mypy
.venv/bin/agent-gateway --check-contracts
.venv/bin/agent-gateway --check-config-schema
python3 scripts/check_overfitting.py
PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t .
```

结果：ruff 通过（557 files already formatted）；mypy `Success: no issues found in 502 source files`；`contracts ok`；`config schema ok`；overfitting 0；unittest `Ran 1985 tests OK (skipped=1)`。
