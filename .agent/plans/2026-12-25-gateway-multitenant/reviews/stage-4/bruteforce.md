# 阶段 4 全量暴力与压测

## 新增与回归用例

- `tests/bruteforce/test_stage4_soak.py`：2 个用例，240 次随机混合操作（解析/越权拒绝/LLM profile/计数）验证跨租户边界；40 轮随机损坏注册表与 6 线程并发注册 18 条故障注入，断言泄漏与崩溃均为 0。
- 回归全阶段暴力测试：`tests.bruteforce.test_stage2_layers_runtime`（含并发网络与整理写入）、`test_stage3_project_llm`、`test_stage4_soak`、`tests/test_multitenant_scope_matrix.py` 全部通过。

## 发现与修复

全量套件暴露 `store.connect` 并发首次建库时 `PRAGMA journal_mode=WAL` 与 `busy_timeout` 顺序问题引发 `database is locked`（`test_concurrent_network_and_consolidation_writes_stay_in_scope` 偶发错误）。修复：先设置 `PRAGMA busy_timeout=10000`，再经 `_ensure_wal` 检查既有 journal mode 并对 locked 做有界退避重试（仅锁错误重试，最多 8 次）；修复后该并发用例连续 8 次通过，全量 2013 tests OK。

## 结果

```text
Ran 2 tests in 0.171s
OK
Ran 2013 tests in 74.710s
OK (skipped=1)
```

进程角色 E2E `e2e_dual_tenant.py` 返回 `ok=true`，无端口/socket/锁残留。
