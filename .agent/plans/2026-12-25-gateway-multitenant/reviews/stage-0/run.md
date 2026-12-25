# 阶段 0 真实进程实跑（2026-12-25 UTC+8）

## 环境

- 宿主 macOS，临时 `HOME`/`GATEWAY_HOME`，临时端口 19011（双租户 JWT）/19012（local 模式）。
- 真实启动 `python -m agent_gateway.services.edge.server`；租户 `acme`/`beta` 各自独立根目录与 `agent-gateway.yaml`；mock JWKS 由测试脚本生成 RSA 密钥对并写入临时文件。
- 不触碰生产配置/数据/凭据。

## 双租户 JWT 实跑

命令：`cd agent-gateway && .venv/bin/python /tmp/stage0_run.py`

```text
TENANT_RESULTS [
  ["acme no token", 401, "unauthorized"],
  ["acme valid token", 200, "partial"],
  ["acme with beta token", 401, "invalid_token"],
  ["beta valid token", 200, "partial"],
  ["malformed token", 401, "invalid_token"]
]
TENANT_LOG_HAS_TOKEN False
LOCAL_STATUS 200 partial
LOCAL_FORGED_HEADER 200 partial
```

验证点：

- 命名租户缺少 token 返回 `401 unauthorized`；有效 JWT 可访问且按租户隔离；另一租户 token 返回 `401 invalid_token`；畸形 token 返回 `401 invalid_token`。
- local 模式 loopback 返回 200；伪造 `x-user-id: mallory` 不影响身份（仍 200 且 Principal 为本地用户）。
- 日志未包含 token 原文。

## 观测端点实跑

命令：`.venv/bin/python /tmp/stage0_obs.py`

```text
HEALTH 200 {"status": "ok", "ready": false, "tenant_id": "acme", "auth_mode": "jwt"}
STATUS_SCOPE 200 {"scope_id": "personal:acme:alice", "migrations": {"scope_backfill_remaining": 0}, "status": "partial"}
STATUS_BAD_SCOPE 400 scope_invalid
METRIC agent_gateway_jwks_age_seconds{source="file"} 0.004
METRIC agent_gateway_scope_backfill_remaining 0
EVENTS ['jwks_refresh', 'scope_resolved']
TOKEN_IN_LOG False
```

## 迁移 CLI 实跑

`tests.test_schema_v12_migration.test_cli_dry_run_apply_backup_and_idempotency` 通过子进程真实运行 `scripts/migrate_memory_scope.py`：

- `--dry-run` 返回 `needs_upgrade=true`，不写库；
- `--apply` 生成 `memory_graph.pre-scope-*.sqlite` 备份，升级到 v12 并回填默认个人 scope，再次执行 `updated=0`。

## 结论

两租户 JWT、本地模式、观测端点与迁移 CLI 真实运行符合阶段 0 验收（L3 进程实跑）。
