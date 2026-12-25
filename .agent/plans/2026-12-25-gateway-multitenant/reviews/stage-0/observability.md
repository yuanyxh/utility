# 阶段 0 可观测性验收（2026-12-25 UTC+8）

## 证据级别

- L2：真实进程 + 临时 HOME/端口 + mock JWKS 文件，请求真实进入 gateway-edge，读取真实 `/health`、`/metrics`、`/api/runtime/status` 与落盘日志。
- L1：契约与单测覆盖事件规格、字段白名单及低基数断言。

## 验收内容

### 事件

新增并导出到 `contracts/observability.json`：

- 认证：`auth_denied`、`invalid_token`、`jwks_refresh`、`jwks_fetch_failed`、`jwks_stale`、`scope_resolved`、`scope_invalid`
- 项目配置：`project_config_loaded`、`project_config_invalid`、`project_config_secret_rejected`、`project_path_denied`
- 迁移：`migration_started`、`migration_progress`、`migration_completed`、`migration_backup_failed`、`legacy_scope_backfill`
- 为后续阶段预留的事件名已同步登记（`cross_scope_denied`、`promotion_*`、`consolidate_truncated`、`network_build_truncated`、`proxy_auth_denied`、`usage_scope_missing`、`llm_profile_resolved`、`scope_rebuild`、`entity_merge_blocked_cross_scope`）

真实运行（`/tmp/stage0_obs.py`，临时租户 `acme`，JWT 模式，mock JWKS）：

```text
HEALTH 200 {"status": "ok", "ready": false, "tenant_id": "acme", "auth_mode": "jwt"}
METRICS_STATUS 200
METRIC agent_gateway_components_ready{component="memory_worker"} 0
METRIC agent_gateway_components_ready{component="scheduler_worker"} 0
METRIC agent_gateway_jwks_age_seconds{source="file"} 0.004
METRIC agent_gateway_scope_backfill_remaining 0
STATUS_SCOPE 200 {"scope_id": "personal:acme:alice", "migrations": {"scope_backfill_remaining": 0}, "status": "partial"}
STATUS_BAD_SCOPE 400 scope_invalid
EVENTS ['jwks_refresh', 'scope_resolved']
TOKEN_IN_LOG False
```

两租户拒绝/成功混合实跑（`/tmp/stage0_run.py`）日志事件含：`auth_denied`（`missing_token`、`invalid_token`、`local_non_loopback`）、`invalid_token`、`jwks_refresh`、`scope_resolved`；日志文件中检索 JWT 原文结果为 `False`。

### 指标

`/metrics` 新增低基数指标（已加测试断言不含 `tenant`/`user` 标签值）：

- `agent_gateway_auth_denied_total{reason}`（`reason` 仅固定类别：`missing_token`、`invalid_token`、`local_non_loopback`、`config_error`、`context_not_found` 等）
- `agent_gateway_jwks_age_seconds{source}`（`source=file|url`）
- `agent_gateway_scope_backfill_remaining`
- `agent_gateway_components_ready{component}` 与既有 `agent_gateway_component_ready{component}` 并存
- `agent_gateway_scope_denied_total{reason}` 事件/指标框架已预留在阶段 1 启用前不影响当前输出

### 端点

- `/health` 新增 `tenant_id`、`auth_mode`（additive）。
- `/api/runtime/status` 支持 `scope_id` 查询，非法 scope 返回 `400 scope_invalid`，响应新增 `migrations.scope_backfill_remaining`。
- `/metrics` 输出低基数 Prometheus 文本；真实运行确认 200 且包含上述新指标。

## 脱敏扫描

- 自动化：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_observability_contract tests.test_runtime_status` 全部通过；`test_metrics_are_low_cardinality_prometheus_text` 断言 `"tenant"`、`"user"` 不出现在指标文本。
- 日志扫描：真实运行日志中未出现 JWT 原文（`TENANT_LOG_HAS_TOKEN False`、`TOKEN_IN_LOG False`）；事件字段仅包含 `tenant_id`、`scope_id`、`reason`、`source`、`key_count`、`age_seconds` 等，不包含 token、正文或凭据。
- 契约扫描：`contracts/observability.json` 经 `--export-contracts` 重导并通过 `tests/test_contracts_sync.py`、`tests/test_observability_contract.py`。

## 结论

阶段 0 可观测性事件、指标、端点与脱敏均验收通过（L2）。
