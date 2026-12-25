# 阶段 1 暴力测试（2026-12-25 UTC+8）

阶段 1 的随机越权矩阵、并发竞态与畸形 scope 负载全部被拒绝或隔离，未发现跨 scope 泄漏。

## 用例清单

`agent-gateway/tests/bruteforce/test_stage1_scope_isolation.py` 包含 6 个用例：

- `test_random_scope_matrix_never_leaks`：随机 tenant/user/scope 组合读写与召回不串。
- `test_concurrent_writes_concurrent_reads_stay_isolated`：并发写入与读取保持隔离。
- `test_concurrent_scoped_writes_isolated`：多线程并发写入各自 scope。
- `test_random_graph_walk_never_crosses_scope`：随机图遍历不跨越 scope。
- `test_malformed_and_bounded_scope_payloads_rejected`：畸形与超长 scope 负载被拒绝。
- `test_missing_or_oversized_scope_fails_closed`：缺失或超限 scope fail-closed。

## 实跑记录

本机执行：

```bash
cd agent-gateway
PYTHONPATH=src .venv/bin/python -m unittest tests.bruteforce.test_stage1_scope_isolation -v
```

结果：

```text
Ran 6 tests in 0.650s
OK
```

VM `utility-env` 上将该文件与 8 个阶段 1 测试套件一起执行，结果：

```text
Ran 67 tests in 1.871s
OK
```

## 覆盖边界

- 已覆盖：随机越权矩阵、并发读写竞态、图遍历跨 scope、畸形 scope 与超长负载。
- 未覆盖（L3 待验）：长时间压测、多主机同时共享 Qdrant 的跨实例竞态；当前 VM 与实跑使用本地 Qdrant 与临时租户根目录。

## 结论

阶段 1 暴力测试在主机与 VM 隔离环境均通过（L2）。
