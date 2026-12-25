# 阶段 2 暴力测试（2026-12-25 UTC+8）

阶段 2 的随机跨 scope 沉淀、并发网络写入、并发缓存、三模式检索与质量统计压力测试全部通过，未发现跨 scope 泄漏或串扰。

## 用例清单

`agent-gateway/tests/bruteforce/test_stage2_layers_runtime.py` 包含 6 个用例：

- `test_random_cross_scope_supersede_never_changes_status`：随机抽取两节点跨 scope 执行 supersede，全部拒绝且状态保持 active。
- `test_concurrent_network_and_consolidation_writes_stay_in_scope`：6 线程并发写入三用户神经元、成员与激活，跨用户突触全部被拒绝。
- `test_concurrent_embed_query_cache_isolated_per_scope`：并发查询 embedder 缓存按 scope 隔离，缓存键包含 layout/tenant/scope。
- `test_prompt_cache_isolated_across_scopes_under_concurrency`：并发读取 scoped 提示词，内容按 scope 隔离且缓存按 bucket 计数。
- `test_random_retrieval_modes_never_leak_foreign_scope`：随机 24 轮 personal/authorized/global 检索结果可复现，且永不返回未授权 scope 或其他租户内容。
- `test_concurrent_quality_stats_stay_user_scoped`：并发写入质量事件后各用户统计互不可见。

## 实跑记录

主机执行：

```bash
cd /Users/yuanyxh/Documents/selfdata/projects/agent-gateway
PYTHONPATH=src .venv/bin/python -m unittest tests.bruteforce.test_stage2_layers_runtime -v
```

结果：

```text
Ran 6 tests in 0.430s
OK
```

VM `utility-env` 上将该文件与阶段 2 新增测试及 `test_auth_jwt` 一起执行，结果：

```text
Ran 53 tests in 2.674s
OK
```

## 覆盖边界

- 已覆盖：随机跨 scope supersede、并发网络与成员写入、并发 embedder/提示词缓存、随机三模式检索、并发质量统计隔离。
- 未覆盖（L3 待验）：长时间高压压测、多主机共享 Qdrant 的跨实例竞态、真实外部 LLM 网络抖动下的 proxy 并发；当前实跑与 VM 使用本地 SQLite、临时租户根目录与本地假上游。

## 结论

阶段 2 暴力测试在主机与 VM 隔离环境均通过（L2）。
