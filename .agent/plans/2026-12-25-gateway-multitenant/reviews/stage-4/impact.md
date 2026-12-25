# 阶段 4 影响点汇总

## 改动范围

- 新增 `scripts/e2e_multitenant_scope.py`、`tests/test_multitenant_scope_matrix.py`、`tests/bruteforce/test_stage4_soak.py`。
- 修改 `scripts/e2e_dual_tenant.py`（JWT 双租户、每租户两用户、跨租户拒绝断言）。
- 修复 `services/memory/store.py` 并发建库 WAL 初始化（`_ensure_wal` + `busy_timeout` 顺序）。

## 影响面核对

- `store.connect` 为记忆图写入/读取公共入口；修改仅影响首次连接时 journal mode 设置顺序与锁重试，不改 schema、事务或查询语义。调用方覆盖 `store.py` 各 CRUD、投影、快照、网络与测试；阶段 2 并发网络/整理暴力用例连续 8 次通过，全量 2013 tests OK。
- `e2e_dual_tenant.py` 仅测试脚本；JWT 模式使用隔离临时 JWKS/JWT 与 mock 上游，不携带真实凭据。
- 矩阵与 soak 测试为新增隔离测试，不修改生产路径。

## 说明

阶段 3/4 新符号已通过 `agent-gateway graph index` 重建后由 `project_impact` 确认（见 `reviews/stage-3/impact.md`）；本阶段新增测试与脚本为叶子节点，无生产调用方。
