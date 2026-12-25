# 阶段 2 Review 2（运行面、proxy 与契约）与复核

日期：2026-12-25 UTC+8；范围：`agent-gateway` 阶段 2 T15-T16 与运行面（token-proxy 多用户/多租户、usage 查询、检索三模式、健康探测、projection 租约），以及 utility 契约同步。复核方式：实现者在代码冻结后按运行面与协议维度逐项复核，并用真实进程实跑、全量测试与 VM 测试交叉验证；当前环境未启用独立子代理，存在确认偏差风险。

## 阻断项

| # | 发现 | 修复 | 复核证据 |
| --- | --- | --- | --- |
| R2-1 | `core.auth._header` 把 aiohttp `Request`（Mapping 无 ASGI scope）误当 ASGI，读取不到 Authorization/tenant 头，JWT proxy 全部返回 missing token | `_header` 优先读取 `handler.headers.get`，保留 ASGI 回退；`_client_host` 兼容 ASGI scope、aiohttp `.remote`、Starlette `.client.host` | `test_proxy_multiuser`、`test_auth_jwt` 与真实实跑通过 |
| R2-2 | 多租户 proxy 首次请求时未初始化各租户 usage DB，usage 写入失败/丢数据 | 新增 `ensure_usage_db(context)` 线程安全按租户/root 双库初始化，在认证成功与 local 路径调用 | `test_users_and_tenants_are_isolated_end_to_end` 与实跑 `usage_rows` 通过 |
| R2-3 | JWT 部署没有 token 时 `/health` 被认证拦截，`minod` 健康探测失败并关闭所有角色 | edge 与 proxy 对无 `Authorization` 的 `GET /health` 返回最小公开响应（不含 tenant 与 worker 明细）；带无效 token 仍拒绝；本地模式行为保持 | `test_jwt_edge_health_is_public_without_tenant_context`、`test_jwt_requires_token_and_rejects_cross_tenant` 与实跑 health 通过 |
| R2-4 | projection 心跳线程在 ack 之后 `renew` 返回 False 并置 lost，drain 误把已成功任务降级为失败；删除路径在任何 ack 前先批量 ack 会清掉当前任务 owner | 去掉 ack 后 lost 降级；`_process_job` 校验 ack 返回值，租约丢失记日志并返回 failed；删除路径先 ack 当前任务再批量 ack | `test_memory_projection` 31 通过；心跳测试单独重复 5 次通过；全量 1985 用例通过 |

## 应修项

| # | 发现 | 修复 | 复核证据 |
| --- | --- | --- | --- |
| R2-5 | usage summary/tools/layers 用 `TenantContext.default_local()` 读库且无主体过滤，JWT 用户可互相看到 | 新增 `_usage_scope_sql`，按 tenant + 可读 scope 或同用户 legacy 空 scope 过滤，使用当前请求 tenant 的 DB | `test_users_and_tenants_are_isolated_end_to_end`、`test_jwt_requires_token_rejects_cross_tenant` 通过 |
| R2-6 | 命名租户缺失 `GATEWAY_USER_ID` 时被隐式改为 tenant_id | `tenant_from_env` 与 `env_builder` 三个环境构建入口缺失 user 时抛 `TenantError`；`local` 模式不要求 | `test_named_tenant_requires_user_in_env_builder` 通过 |
| R2-7 | 检索 trace 未带返回 scope、无当前 scope 时过滤缺失；三模式越权只在底层报错 | `trace` 补 tenant/scope 回退与过滤；pipeline 响应/trace 输出 `scope_id/scope_mode`；`resolve_retrieval_mode` 校验项目 tenant/mode 授权，`tool_recall` 拒绝未授权并返回 `scope_invalid` | `test_retrieval_modes` 4 用例、`test_process_state_isolation` 通过 |
| R2-8 | `quality_events` 无 tenant/scope 列，context 为空时租户标识丢失；`anchor_embeddings` scope 过滤优先当前 ref 导致多可读 scope 漏读 | 质量表自动补列并写 tenant/user/scope、stats 过滤、ctx 空时回退 `scope_ref.tenant_id`；`_scope_allow` 优先当前 `readable_scope_ids` 再回退 ref | `test_process_state_isolation`、`test_quality_service`、`test_stage2_layers_runtime` 通过 |
| R2-9 | utility 侧契约未同步阶段 2 配置与观测字段 | 复制 `config/conventions/observability/quality.json` 并运行 `gen-config-schema.py` 更新 `GatewayConfigSchema.swift` | utility `gen-contracts.py --check` 8 生成器通过、`check-contracts.py` 17 checks 通过 |

## 阶段 3 跟踪建议

- `memory.scopes` 配置仅进入 gateway 契约与 utility schema；设置页表单、`default-config.yaml` 与文档同步按 T20 跨仓契约/文档任务处理，避免本阶段提前扩散变更面。
- 公共 `/health` 在 JWT 部署下不返回 worker 明细；管理员可持有效 token 调用完整健康/运行状态接口。

## 复核结论

阻断项与应修项全部关闭。复核后执行：

```bash
cd agent-gateway
.venv/bin/ruff format --check src tests scripts
.venv/bin/ruff check src tests scripts
.venv/bin/mypy
.venv/bin/agent-gateway --check-contracts
.venv/bin/agent-gateway --check-config-schema
python3 scripts/check_overfitting.py
PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t .
```

结果：ruff 通过；mypy `Success: no issues found in 502 source files`；`contracts ok`；`config schema ok`；overfitting 0；unittest `Ran 1985 tests OK (skipped=1)`。utility 侧 `swift build`、`scripts/gen-contracts.py --check`、`scripts/check-contracts.py`（17 checks）、`bash scripts/run-tests.sh`（`Executed 326 tests, with 0 failures`）与 overfitting 检查均通过。
