# 阶段 2 影响点检查（2026-12-25 UTC+8）

阶段 2 改动符号的调用方与影响面已通过 `project_impact` 检查，截断结果与索引边界已标注，并补充全量测试与真实实跑交叉验证。

## 工具结果

对 `agent-gateway` 调用 `project_impact`（`direction=callers`，`builtAt=2026-12-25T13:20:15.574Z`）：

| 符号 | total | 主要影响面 |
| --- | --- | --- |
| `promote_memories` | 5 | 新 promotion 流程，`test_consolidation_scope` 覆盖节点/边/审计与越权 |
| `promote_network_edge` | 5 | 新跨层突触，`test_network_layers` 覆盖 scope 校验与可见性 |
| `run_daily` | 28 | 记忆 consolidation 调度、`service.consolidation_run`、维护与测试 |
| `migrate_network` | 36 | 神经网构建脚本、lifecycle、consolidate、桥接与归档测试 |
| `resolve_retrieval_mode` | 62 | 检索与 scope 解析链路、config/embedder/prompt_loader/IPC |
| `tool_recall` | 12 | memory-worker IPC、recall 服务与范围检索测试 |
| `authenticate_request_with_context` | 37 | edge、proxy、mesh 与认证测试 |
| `gateway_log_middleware` | 9 | proxy 入口、trace 与契约/观测测试 |
| `record_event` | 9 | quality service、REST routes 与质量测试 |
| `embed_query` | 89 | embedder 调用方：检索、anchors、fact_relevance、hot、runtime 等 |
| `template` | 98 | 提示词读取链路：锚点、摘要、合并、检索与设置契约 |
| `notes_dir` | 86 | 笔记路径调用方：runtime status、l10n、log_utils、CLI 与脚本 |

`project_impact` 自报 `not_covered: ["dynamic_reference", "multi_hop_re_export"]`；部分结果 `truncated=true`，已结合 `project_lookup`、源码复核与全量测试确认，不将截断结果当作「全部」。

## 核对结论

- 分层沉淀：consolidation 活跃节点/摘要/成员/采样、跨 scope supersede 与 `run_daily/weekly` 均按 scope 过滤；promotion 显式校验租户与授权、复制节点元数据 scope、写 `memory_edges` 跨 scope 边、`promotion_audit` 审计，并校验神经网源/目标神经元归属；跨层 synapse 统一写入目标网络与目标 scope。
- 分层神经网：`networks/scopes` 规范化、`NetworkScope` 解析与缓存键；构建游标/续跑、成员分组、突触/桥接/度上限、激活传播、重放、强化与缓冲均按网络与 scope 隔离；跨 scope 边仅在可读目标 scope 下可见；非本地 scope 的 episode neuron id 带 scope 前缀避免冲突。
- 进程状态：embedder 查询缓存按 layout/tenant/scope 分桶且 LRU 128；prompt 缓存按 tenant/root/feature/lang/scope 分桶且每桶 128；synonyms 缓存 key 含 tenant/root/mtime/raw；quality 缓存键含 tenant/scope，质量统计按 tenant/可读 scope 过滤；trace 环形缓冲记录并过滤 scope；`notes_dir` 按 scope 隔离并迁移 legacy 笔记；graph index 缓存 key 含 network scope。
- token-proxy：JWT 逐请求验签并绑定 Principal/ScopeRef；多租户按 tenant 路由 provider 与 usage DB；usage summary/tools/layers 按主体与可读 scope 过滤；`record_usage`/`gateway_log` 写 tenant/user/scope/agent；命名租户缺少 `GATEWAY_USER_ID` 拒绝启动与请求；本地模式保持单租户行为。
- 三模式检索：`resolve_retrieval_mode` 校验项目租户与模式授权；personal/authorized/global 过滤结果不跨租户；pipeline 响应与 trace 输出一致的 `scope_id/scope_mode`；`tool_recall` 拒绝未授权 global 并返回 `scope_invalid`。
- 运行面：projection drain 租约 heartbeat 与 ack 竞争修复（ack 返回值校验、删除路径先 ack 当前任务再批量 ack、去掉 ack 后误降级）；JWT 部署 `/health` 公共最小响应保证角色健康探测。

## 结论

影响点检查完成并落盘（L1 调用图 + L2 全量测试与真实实跑验证）；动态引用与 re-export 依赖全量测试覆盖。
