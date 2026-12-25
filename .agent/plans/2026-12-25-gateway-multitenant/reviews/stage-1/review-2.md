# 阶段 1 独立 Review 2（协议与运行面）与复核

日期：2026-12-25 UTC+8；范围：`agent-gateway` 阶段 1 协议、IPC、后台维护与配置面，审查者不参与实现。

## 阻断项

| # | 发现 | 修复 | 复核证据 |
| --- | --- | --- | --- |
| R2-1 | IPC `_identity_for` 对命名租户空 `user_id` 仍合成 local 主体 | 命名租户 `user_id` 为空直接抛 `IpcError(IPC_TENANT_INVALID)`；保留非空内部 worker 测试兼容 | `test_ipc_scope`、`test_ipc_protocol`、全量测试通过 |
| R2-2 | IPC `_validate_tenant` 未展开父子 scope；scope 解析失败静默回退 | 在租户 graph 连接上展开 `readable_scopes` 校验 `scope.scope_id`；解析异常返回 `IPC_TENANT_INVALID` 并终止请求 | `test_ipc_scope` 通过 |
| R2-3 | `edge/app` scope 解析未连接租户数据库，父级/组 scope 无法展开 | 认证后进入 `bind_tenant_context` 与 `memory_store.connect()` 执行 `scope_filter_for` / `resolve_scope` | `test_tenant_multi_user`、`test_edge_server` 通过 |
| R2-4 | 后台维护按调度用户单一 scope 运行，其他用户（如 bob personal）不被归档/沉淀 | 维护 RPC 使用 `tenant_wide_scope_filter` 绑定租户内全部已知 scope；归档 hot 扫描改为 scope 过滤；维护锚点刷新按 scope 分组调度 | `test_memory_scope_isolation`、`test_memory_consolidate`、全量测试通过 |

## 应修项

| # | 发现 | 修复 | 复核证据 |
| --- | --- | --- | --- |
| R2-5 | `scope_filter_for_context(explicit context)` 未用显式 context 打开数据库，展开依赖当前线程上下文 | 新增 `_connection_for_context(context)`，显式 context 无连接时临时打开并在返回前关闭 | `test_scope_resolver`、全量测试通过 |
| R2-6 | `graph.add_edges` 写入的边无 `scope_id`，可形成无主边 | 按两端节点 scope 计算边 scope；两端无公共 scope 拒绝写入；写入与冲突更新 `scope_id` | `test_memory_graph`、新增 `test_graph_walk_filters_cross_scope_nodes` 通过 |
| R2-7 | `prune_history` 跨 scope 删除历史 scan/outbox | 按当前 scope 过滤，legacy 空 scope 仅在允许迁移时纳入 | `test_memory_scope_isolation` 与全量测试通过 |
| R2-8 | `strength`/`forgetting` 衰减与 `unbind_weak`、`enforce_degree_cap` 以全局表为范围，跨 scope 互改 | 衰减、解绑与 degree cap 增加 scope 条件，legacy 空 scope 由 `legacy_unscoped_visible()` 门控 | `test_forgetting`、`test_memory_consolidate` 通过 |
| R2-9 | 神经网 neuron/synapse/activation 写入未带 scope，候选分组未过滤 scope | `ensure_neuron`/`upsert_neuron`/`upsert_synapse`/`upsert_activation` 写入 `scope_id`；`write_bridges` 写入 scope；`_group_nodes` 按 `node_visible` 过滤 | `test_memory_network`、`test_anchor_summary`、全量测试通过 |
| R2-10 | 队列统计读取未显式传入当前 scope | `service._queue_stats` 传 `scope_filter=self._scope_filter()`；`sync_store._queue_stats` 支持 scope 过滤 | 全量测试通过 |
| R2-11 | 每次请求独立打开 scope 数据库连接的性能与错误路径未显式关闭 | `_scope_connection` 在 `finally` 关闭；`scope.py` 临时连接同样在 `finally` 关闭 | `test_ipc_scope`、全量测试通过 |
| R2-12 | `anchor_summary_refresh` 状态只统计总数，无法按 scope 隐藏 inflight | `status(allowed_scopes)` 按 job key 的 scope 过滤 inflight | `test_anchor_query_budget` 通过 |

## 阶段 2 跟踪建议

- 神经元 ID 与 episode 唯一约束目前仍按租户共享键；阶段 2 T13 的分层神经网将引入 `networks/scopes` 规范化与跨 scope 隔离测试，不阻塞阶段 1 的读写与检索隔离。
- 共享 Qdrant 多实例并发与长时压测列入阶段 4 全量暴力/压测。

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

结果：ruff 通过；mypy `0 issues`；unittest `Ran 1946 tests OK (skipped=1)`；`contracts ok`；`config schema ok`；overfitting `0 findings (clean)`。utility 侧 `swift build`、`bash scripts/run-tests.sh`（326 tests）、`gen-contracts.py --check`、`check-contracts.py` 与过拟合检查均通过。
