# 阶段 1 影响点检查（2026-12-25 UTC+8）

阶段 1 改动符号的调用方与影响面已通过 `project_impact` 检查，索引陈旧与未覆盖类型已标注。

## 工具结果（首批）

对 `agent-gateway` 调用 `project_impact`（`status=ok`，`truncated=true`，`builtAt=2026-12-25T07:22:58.939Z`）：

| 符号 | total | 结论 |
| --- | --- | --- |
| `resolve_scope` | 130 | 入口集中于 IPC、edge、scope 测试与 memory service |
| `merge_entities` | 92 | 实体合并链路与跨 scope 提案测试覆盖 |
| `ensure_default_anchors` | 112 | 画像与默认锚点写入已按 scope 复合键隔离 |
| `drain_queue` | 67 | 投影队列按 job scope 恢复上下文 |
| `cold_point_id` | 130 | cold 点 id 纳入 scope，写入与召回共用 |
| `set_memory_status` | 68 | 按 id 状态变更前置 scope 校验 |
| `scope_filter_for` | 149 | 检索、记忆、投影与 IPC 统一入口 |
| `visible_to` | 119 | 检索结果与边扩展统一过滤 |

## 工具结果（复核补充）

修复第二批 Review 项后再次调用 `project_impact`（`status=ok`，`truncated=true`，`builtAt=2026-12-25T09:52:09.721Z`）：

| 符号 | total | trace_id |
| --- | --- | --- |
| `tenant_wide_scope_filter` | 103 | `gi_20261225_f0240dde` |
| `scope_filter_for_context` | 183 | `gi_20261225_fb794d89` |
| `add_edges` | 118 | `gi_20261225_a0e51c7b` |
| `load_anchor_facts_batch` | 119 | `gi_20261225_ef1c736d` |

## 核对结论

- 请求链路：`gateway-edge` 认证后统一在租户数据库连接上计算 `scope_filter_for` / `resolve_scope`，经 IPC 信封传递 principal 与 scope；`memory-worker` 在请求上下文中执行，维护任务以租户级 scope 视界运行。
- 数据面：节点、边、实体、别名、锚点、摘要、同步 outbox/tombstone/scan、cold 向量均带 scope 字段；跨 scope 读取返回 `not_found`，跨 scope 边写入被拒绝，legacy 空 scope 行仅在 local/trusted 路径可见。
- 检索链路：`LexicalMemoryArm`、`SemanticArm`、`ColdMemoryArm`、`AssociativeArm`、episode/edge 扩展、`NotesArm` 与自动校准覆盖 scope 过滤与缓存键隔离。
- 画像链路：self 锚点按 scope 生成，实体/别名/摘要按 scope 复合键读写，跨 scope 仅记录合并提案。
- 冷层链路：`cold_point_id(scope_id, source_file, content)` 纳入 scope，归档、扫描、校准、投影、矛盾检测与迁移脚本按 scope 处理。
- 后台维护：`worker_rpc` 维护方法使用 `tenant_wide_scope_filter`，归档 scroll 改为 scope 条件，strength/forgetting 衰减与 degree cap 增加 scope 过滤，避免单用户或跨 scope 误改。

## 索引边界

`project_impact` 自报 `not_covered: ["dynamic_reference", "multi_hop_re_export"]`，且索引构建时间早于部分最新行号；动态引用、脚本入口与 re-export 以直接源码核对与全量测试为准。所有查询均取回结果，无默认「全部」假设。

## 结论

影响点检查完成并落盘（L1 调用图 + L2 全量测试验证）。
