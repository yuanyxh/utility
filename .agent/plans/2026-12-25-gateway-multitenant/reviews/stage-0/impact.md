# 阶段 0 影响点检查（2026-12-25 UTC+8）

## 工具与覆盖

对 `agent-gateway` 仓调用 `project_impact`（`direction=both`, `depth=1/2`）：

| 符号 | 结果摘要 |
| --- | --- |
| `TenantContext` | 165 条引用，覆盖 scripts/backfill_*、cli/env_builder、core/auth、core/config、core/settings、edge/app、edge/mesh_runtime 等；核对无绕过租户上下文的调用 |
| `RequestContext` | 75 条引用，涉及 edge 解析与 scoped 入口；阶段 1 T6 将继续扩展 `principal/scope` 字段 |
| `build_asgi` | 99 条引用，覆盖 edge/server、tests 与 REST 路由；新增认证默认安全需所有测试客户端使用 loopback 或有效 JWT |
| `authenticate_request` | 70 条引用，调用点集中在 edge/app、edge/server 与认证测试；`_resolve` 已改为 `authenticate_request_with_context` 避免双次 resolver |
| `load_project_config` | 46 条引用，生产消费方为 `services/graph/project_scan.py`；全量/增量索引共用 `ProjectFilter` |
| `migrate_scope_v12` | 17 条引用，调用方为 `scripts/migrate_memory_scope.py`、`services/memory/store.py`、阶段 0 测试 |
| `validate_tenant_security` | 29 条引用，入口为 `build_edge_application` 与 `serve`；新增 bind/port/gatewayId 校验已覆盖启动路径 |

## 索引陈旧说明

`project_impact` 返回的 `builtAt` 为 `2026-12-25T04:33:37.826Z`，部分条目仍引用已删除的 `_unverified_tenant` 旧函数与旧行号；新建/重构符号的调用关系以测试与直接源码核对为准，已在本报告与 `run.md` 中记录。索引未覆盖动态引用与多跳 re-export（工具自报 `not_covered`）。

## 影响点核对结论

- 认证路径：所有 gateway-edge 路由（MCP/REST/mesh 除 mesh 由独立 token 保护外）先认证；旧 header 身份用法已由认证覆盖，测试 `test_edge_server`、`test_auth_jwt`、`test_mcp_http_surface` 等通过。
- 数据升级路径：`store.connect` 升级统一触发 v12 回填与重建，锚点/别名/摘要/合并相关写入改用复合冲突目标；全量 1885 tests 通过（含 anchors migration、self anchor、fact relevance）。
- 项目配置路径：graph 全量 `_discover` 与增量 `_index_file/_index_batch/_prepare` 共用 `ProjectFilter`；测试验证过滤一致。
- mesh 路径：错误 token 不再回退 loopback，本地无 token 回退仅用于未配置 token 的兼容场景；跨租户 peer token 拒绝测试通过。
- 配置契约：`server.auth.*` 归 gateway-owned（`OWNER_GATEWAY`），避免宿主设置面遗漏；报告记录该决策。

## 结论

影响点检查已完成并记录索引陈旧边界（L1 调用图 + L2 测试验证）。
