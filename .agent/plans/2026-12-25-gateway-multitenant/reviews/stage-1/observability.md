# 阶段 1 可观测性验收（2026-12-25 UTC+8）

阶段 1 新增的 scope 事件已登记进契约、带字段白名单并经过真实进程日志与脱敏核验。

## 证据级别

- L2：真实启动 `gateway-edge`、`memory-worker`、`scheduler-worker`，通过临时租户 `acme` / `beta` 的 JWT 请求触发真实日志落盘。
- L1：`tests.test_observability_contract`、`tests.test_retrieval_scope_isolation`、`tests.test_memory_scope_isolation` 覆盖事件规格与字段断言。

## 事件与字段

新增或补齐的事件在 `contracts/observability.json` 中定义，字段只包含标识类值：

- `scope_resolved`：`tenant_id`、`scope_id`、`scope_count`。
- `scope_invalid`：`tenant_id`、`reason`，用于越权 scope 与非法 scope 解析失败。
- `cross_scope_denied`：`tenant_id`、`scope_id`、`reason`，覆盖按 id 读取/删除/改状态及 cold forget。
- `legacy_scope_backfill`：`tenant_id`、`scope_id`、`updated`；命名租户 JWT 下未迁移的 legacy 行不被首个 JWT 请求接管。
- `entity_merge_blocked_cross_scope`：跨 scope 合并被阻断时记录。
- `scope_rebuild`：scope 重建流程记录。
- `agent_id_unverified`：local 模式请求携带 `agent_id` 标签时记录；JWT 模式 `agent_id` 只来自 claims。

事件字段与 `event_fields()` 白名单保持一致，不包含正文、查询词、token 或凭据。

## 真实运行核验

`/tmp/stage1_run.py` 真实进程实跑日志扫描结果：

```json
{
  "logs": {
    "has_token": false,
    "has_secret_content": false,
    "has_cross_scope_event": true
  }
}
```

日志尾部包含 `scope_resolved`（`tenant_id=acme`、`scope_id=personal:acme:alice` / `personal:acme:bob`、`scope_count=1`）与 `cross_scope_denied`（`reason=forget_cold`、`scope_id=personal:acme:alice`）。

本地 `local` 单用户 smoke 日志扫描结果：

```json
{
  "logs": {
    "has_secret_content": false,
    "has_scope_resolved": true
  }
}
```

## 脱敏与契约检查

- 自动化：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_observability_contract` 通过；该测试断言 server 事件集合包含 `agent_id_unverified` 等阶段 1 事件。
- 日志扫描：真实运行日志未出现 JWT 原文（`has_token=false`），未出现记忆正文（`has_secret_content=false`）。
- 契约检查：`.venv/bin/agent-gateway --check-contracts` 输出 `contracts ok`；utility 侧 `Sources/Gateway/observability.json` 已同步，`python3 scripts/check-contracts.py` 输出 `17 checks` 通过。

## 结论

阶段 1 可观测性事件、字段白名单、真实日志与脱敏验收均通过（L2）。
