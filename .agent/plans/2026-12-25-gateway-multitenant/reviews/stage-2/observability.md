# 阶段 2 可观测性验收（2026-12-25 UTC+8）

阶段 2 的分层、进程状态、proxy 与检索事件均补充 tenant/scope 字段并通过契约、真实日志与脱敏核验。

## 证据级别

- L1：`tests.test_observability_contract`、`tests.test_process_state_isolation`、`tests.test_proxy_multiuser`、`tests.test_retrieval_modes` 断言事件字段与过滤行为；契约检查覆盖 `contracts/{config,conventions,observability,quality}.json`。
- L2：`/tmp/stage2_run.py` 真实启动 `minod --serve --service all`（命名租户 `acme` JWT 与 `local` 单用户两场景），触发真实 proxy、edge、memory 与 scheduler 日志落盘。

## 事件与字段

- 质量观测：`quality_score`、`quality_batch`、`quality_warning` 新增可选字段 `tenant_id`、`scope_id`，仅在当前请求上下文存在时输出；`QualityStore` 表新增 `tenant_id/user_id/scope_id` 列并自动补列迁移。契约 `conventions.json`、`observability.json`、`quality.json` 已同步。
- proxy 日志：`gateway_log` 表新增 `scope_id`、`agent_id` 列；`record_gateway_log` 记录 JWT 主体与 scope，`usage_record` 写入 `api_usage` 的 `tenant_id/user_id/scope_id/agent_id`。
- 检索追踪：`retrieval.trace` 记录并回退当前 tenant/scope，`recent/stats` 按当前 tenant 与可读 scope 过滤；检索响应与 trace 均输出 `scope_id/scope_mode`。
- 分层沉淀：promotion 流程输出 `promotion_started`、`promotion_completed`（含 `target_scope_id/count`）与 `promotion_denied`（含 `reason/scope_id`）；promotion 结果落 `promotion_audit` 表。
- 配置与契约：`memory.scopes` 新增为 gateway 配置键（默认空数组）；`config.json` key_count 373，`owner_summary.gateway.count` 212。
- 公共健康检查：JWT 部署下无 `Authorization` 的 `GET /health` 在 edge 与 proxy 返回最小公开响应（仅状态与服务名，不含 tenant/worker 明细）；带无效 token 仍返回 401。

## 真实运行核验

`/tmp/stage2_run.py` 实跑日志扫描结果：

```json
{
  "logs": {
    "acme": {"has_secret_marker": false, "has_jwt": false, "has_scope_event": true},
    "local": {"has_secret_marker": false, "has_jwt": false, "has_scope_event": true}
  },
  "ok": true
}
```

租户场景日志出现 `scope_resolved`（`tenant_id=acme`、`scope_id=personal:acme:alice` 等）；未出现 JWT 原文与合成正文标记 `SECRET_MARKER`。local 场景同样保留既有 `scope_resolved` 事件。

## 契约与门禁

- gateway：`.venv/bin/agent-gateway --check-contracts` 输出 `contracts ok`；`--check-config-schema` 输出 `config schema ok`；`tests.test_observability_contract` 纳入全量 `Ran 1985 tests OK (skipped=1)`。
- utility：`Sources/Gateway/{config,conventions,observability,quality}.json` 与 `Sources/Core/GatewayConfigSchema.swift` 已同步；`python3 scripts/gen-contracts.py --check` 8 个生成器通过；`python3 scripts/check-contracts.py` 输出 `17 checks` 通过。

## 结论

阶段 2 可观测性字段、契约同步、真实进程日志与脱敏验收通过（L2）。
