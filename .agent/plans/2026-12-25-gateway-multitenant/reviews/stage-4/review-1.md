# 阶段 4 最终审查 1（隔离与并发）

声明：本环境未启用独立多 agent 审查，本轮为当前会话单遍自查，存在确认偏差；按正确性/并发/隔离维度逐项核对。

## 范围

- `tests/test_multitenant_scope_matrix.py`、`tests/bruteforce/test_stage4_soak.py`
- `scripts/e2e_multitenant_scope.py`、`scripts/e2e_dual_tenant.py`
- `services/memory/store.py` 并发初始化修复

## 发现与处理

1. 全量套件暴露 `store.connect` 并发首次建库 `PRAGMA journal_mode=WAL` 顺序在 `busy_timeout` 之前导致 `database is locked`。已调整为先设 `busy_timeout=10000`，并经 `_ensure_wal` 跳过已 WAL 库、对 locked 做有界退避重试；期间误把 `@contextmanager` 挂到 `_ensure_wal` 导致 `connect` 返回生成器，已修正并连续 8 次并发用例通过、全量 2013 tests OK。
2. `e2e_dual_tenant.py` 原使用 local 模式且未显式 `server.auth.mode`，在命名租户下无法验证跨租户拒绝。已改为 JWT 模式（临时 RSA JWKS、每租户两用户令牌），断言双用户 health/status、跨租户 401/403 与 socket/lock 清理。
3. 隔离 E2E 清理目录原位于临时根内导致 `shutil.move` 移入自身；已改为临时根外的 Trash 目录，并验证 `temp_exists=false`。
4. E2E 成功判定最初把 `rc=0`/`dry_run_rc=0` 误当失败；已改为仅显式 `False` 判失败，最终 `E2E_MULTITENANT_OK`。

## 结论

上述 4 项已修复并复跑通过；无剩余阻断项。
