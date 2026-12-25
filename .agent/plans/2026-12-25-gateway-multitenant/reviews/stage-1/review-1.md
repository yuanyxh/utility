# 阶段 1 独立 Review 1（数据面）与复核

日期：2026-12-25 UTC+8；范围：`agent-gateway` 阶段 1（T6-T11）数据面改动，审查者不参与实现。

## 阻断项

| # | 发现 | 修复 | 复核证据 |
| --- | --- | --- | --- |
| R1-1 | `edge/server.main` 仍使用 `StaticTenantResolver`，绕过 `server.auth.members` 成员校验 | `main()` 改用 `MembershipResolver(contexts)`，移除旧导入 | `test_tenant_multi_user`、`test_edge_server` 与全量测试通过 |
| R1-2 | `runtime.activate()` 用 worker 上下文覆盖请求主体，导致 JWT 用户读到错误 scope | 同 root 时优先保留当前绑定 `current_tenant_context()`，`start()` 仍用自身上下文 | `test_runtime_activate_keeps_request_context` 通过 |
| R1-3 | schema v12 自动回填在命名租户 JWT 下由首个请求接管 legacy 空 scope 行 | `_backfill_scope_v12` 在命名租户 JWT 且无默认 scope 时跳过自动接管并记录 `legacy_scope_backfill(updated=0)` | `test_memory_scope_isolation` 与 `test_profile_multi_user` 通过 |
| R1-4 | 检索线程池提交丢失 contextvars，边扩展/关联扩展在无 principal 下运行 | 新增 `_submit_expand`，用 `contextvars.copy_context().run` 提交任务 | `test_retrieval_scope_isolation` 通过 |
| R1-5 | 任意 JWT 可调用 consolidation / rebuild / calibrate / archive run | `service._admin_denied()` 仅放行 local 或含 `admin` 角色；四个管理入口统一返回 403 | `test_admin_guard_blocks_jwt_maintenance_routes` 通过 |

## 应修项

| # | 发现 | 修复 | 复核证据 |
| --- | --- | --- | --- |
| R1-6 | `LexicalMemoryArm` 与 `SemanticArm` 在 JWT 下仍拼接 legacy 空 scope 行 | 统一由 `legacy_unscoped_visible()` 门控；结果循环使用 `metadata_visible` 与 `visible_to` | 新增 `test_lexical_arm_hides_legacy_rows_in_jwt`、`test_semantic_arm_hides_legacy_unscoped_entities_in_jwt` 通过 |
| R1-7 | `SyncStore.claim/prune_history` 会认领或清理其它 scope/legacy 空 scope outbox | `claim` 在 JWT 下排除空 scope；`prune_history` 按当前 scope（legacy 仅在允许时）过滤 scan 与 outbox | 新增 `test_sync_store_does_not_claim_legacy_rows_under_jwt` 通过 |
| R1-8 | 快照续跑复用旧 manifest 时不校验租户/scope；点存在性仅比较 count | export 复用 manifest 前校验 `tenant_id` 与 `scope_ids`；恢复前批量 `retrieve` 校验全部点存在 | `test_snapshot_export_only_target_scope`、`test_snapshot_restore_rejects_unreadable_scope_manifest` 通过 |
| R1-9 | `archive_status` 作用域条件与 archived 条件是 OR 语义；cold 迁移无主点回退到租户默认用户 | 改为 `Filter(must=[archived, scope])`；迁移遇无主点跳过并计数，图边统一更新 `scope_id` | `test_cold_scope_isolation`、全量测试通过 |
| R1-10 | 校准阈值 override key 全局共享，跨用户串用 | JWT 下 key 带 `active_scope_id`，local 保持原 key | 新增 `test_calibration_override_key_is_scope_scoped` 通过 |
| R1-11 | 锚点摘要 `status` 未按 scope 过滤 inflight；批量事实读取与摘要统计未带 scope | `status(allowed_scopes)` 过滤 inflight；`load_anchor_facts_batch` / `_resolve_active_ids` 增加 scope 过滤并传给统计 | `test_anchor_query_budget`、`test_anchor_summary`、全量测试通过 |
| R1-12 | MCP 记忆图 neuron 可见性使用 any 成员，且 associative activated 误用 `memory_id` | `_neuron_visible` 要求全部成员可见；路径/突触过滤 neuron；activated 改用 `neuron_id` | `test_profile_multi_user` 与全量测试通过 |
| R1-13 | 投影租约心跳并发续租导致偶发失败 | `__enter__` 同步续租一次，线程按间隔等待后续租 | 全量测试连续通过 |

## 复核结论

上述阻断项与应修项全部关闭；修复后执行：

```bash
cd agent-gateway
.venv/bin/ruff format --check src tests scripts
.venv/bin/ruff check src tests scripts
.venv/bin/mypy
PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t .
.venv/bin/agent-gateway --check-contracts
.venv/bin/agent-gateway --check-config-schema
python3 scripts/check_overfitting.py
```

结果：ruff 通过；mypy `0 issues`；unittest `Ran 1946 tests OK (skipped=1)`；`contracts ok`；`config schema ok`；overfitting `0 findings (clean)`。
