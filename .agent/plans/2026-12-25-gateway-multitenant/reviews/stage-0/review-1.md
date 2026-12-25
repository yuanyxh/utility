# 阶段 0 独立 Review 1（阻断项）与复核

日期：2026-12-25 UTC+8；范围：`agent-gateway` 阶段 0（T1-T5）改动。

## 发现与关闭情况

| # | 发现 | 修复 | 复核证据 |
| --- | --- | --- | --- |
| R1-1 | `pyproject.toml` 未声明 `PyJWT`/`cryptography`，wheel 安装后认证导入失败 | 依赖加入 `dependencies`（`PyJWT>=2.8,<3`、`cryptography>=42`），与 `requirements.lock` 对齐 | `pyproject.toml` 检查、全量测试与 VM 离线依赖运行通过 |
| R1-2 | schema v12 仅新增列/索引，未真正替换旧单列主键/唯一约束；旧库升级后跨 scope 同名仍冲突 | `upgrade_scope_tables_v12` 以 SAVEPOINT 重命名重建 `entities/anchors/entity_aliases/anchor_summaries`，复制后改名新表；所有 ON CONFLICT 目标同步改复合键 | `test_new_database_has_scope_tables_and_version` 验证同 scope 冲突/跨 scope 同名成功与 anchors 复合主键；全量 1885 tests OK |
| R1-3 | 迁移 CLI 重写前 `--apply` 恒 dry-run；对 v11 库直接走回调路径为空操作 | CLI 区分 dry-run/apply，v11 走 `store.connect` 完整升级（已生成备份），v12 批量游标回填；支持 `--default-scope/--default-scope-name` 传入迁移 | `test_cli_dry_run_apply_backup_and_idempotency` 子进程实跑通过；`pre-scope` 备份命名与幂等 `updated=0` |
| R1-4 | `Principal` 缺少跨租户 scope 校验、非空 readable/active 校验、长度常量与 tenant 非安全字符处理；`has_scope` 语义不严 | `principal.py` 强制 scope 属于 tenant、readable 非空、active 必须可读、tenant 非安全字符 slug+hash、上限 192，`has_scope` 只查 readable | `tests.test_principal_scope` 通过；JWT 测试使用合法 `personal:<tenant>:<user>` scope |
| R1-5 | `scope_store` 回填未处理空 visibility、`INSERT` 覆盖自定义 scope、游标非整数类型、默认 scope 不能传入；`serve`/edge 缺启动安全联动 | `ensure_default_scopes` 改 `ON CONFLICT DO NOTHING`、空值条件包含 visibility、整数游标转换、`default_scope_id` + `ScopeRef` 校验、只更新选中 keys；`serve` 使用统一 contexts 并加 bind/port/gatewayId 校验 | `tests.test_schema_v12_migration`、5 条暴力迁移用例、阶段 0 全量与 VM 测试通过 |
| R1-6 | 认证未对新命名租户缺 `server.auth.mode` fail-closed；JWT 租户解析只支持硬编码 `tenant_id`；加载错误与请求错误映射不完整 | `load_auth_config` 对非 local 租户缺失 mode 抛 `AuthConfigError`；`_tenant_hints` 尝试 header 与常见 tenant/org claim；`authenticate_request_with_context` 区分 `invalid_token`/`unauthorized`/TenantError 400；错误响应 401（`invalid_request` 400） | `test_named_tenant_missing_auth_mode_fails_closed`、`test_custom_tenant_claim_is_used_for_resolution`、`test_invalid_tokens_raise_invalid_token` 通过 |
| R1-7 | 迁移/备份事件与范围指标缺失；备份失败可能留下半截文件 | `scope_store`/`store`/CLI 发射 `migration_started/progress/completed/backup_failed`、`legacy_scope_backfill`；`VACUUM INTO` 失败清理目标；`/metrics` 增 `agent_gateway_scope_backfill_remaining` | 真实运行与 `test_runtime_status`、observability 契约测试通过 |

## 复核结论

上述阻断项全部关闭；修复后执行：

- `PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -p 'test_*.py'` → 1885 tests OK (skipped=1)
- `.venv/bin/ruff format --check src tests scripts && .venv/bin/ruff check src tests scripts` → OK
- `.venv/bin/mypy` → 0 issues
- VM `utility-env` 阶段 0 套件 78 tests OK；两租户 JWT/local 实跑与迁移 CLI 实跑通过
