# 多租户隔离加固 Review 记录（2026-12-26）

## 范围

本计划实现改动：agent-gateway（权限模型/JWT/租户校验/架构加固/v13 迁移/promotion/项目隔离/IPC/JWKS/观测/supervisor/契约）+ utility（宿主边界、ScannerConfig 固定声明配置、任务环境剥离 `GATEWAY_TENANTS`、契约与文档同步）。

## 轮次与结论

| 轮次 | 独立复核范围 | 结论 | 阻塞项与关闭证据 |
|---|---|---|---|
| 1 | 权限模型、admin/限流、写入 scope 校验、JWT claims、租户严格校验、token-proxy 鉴权 | BLOCK → 修复 | `writable_scope_ids` 显式空/缺省语义、local 模式任意非空 Authorization 拒绝、JWT `writable_scope_ids:null` 零写、管理入口与限流覆盖；新增/扩展 `test_write_scope_enforcement.py`、`test_proxy_multitenant_auth.py`、`test_scope_write_permissions.py`、`test_route_access_policy.py` 等 |
| 2 | v13 迁移、self 隔离、promotion、项目路径/ownership、supervisor、IPC 池、JWKS/metrics/trace | BLOCK → 修复 | 迁移冲突合并保留 supports/evidence/valid_to 活跃语义、personal owner 真实用户优先、alias 自匹配修复、supervisor spawn 返回码透传、ScannerConfig 固定 `<project>/.agent-gateway/config.json`、token-proxy 无 token 401 与 header 不一致 401；对应回归测试全绿 |
| 3 | 全量 fresh review（安全/并发/资源） | PASS（功能/安全） | 安全/权限/契约复核无剩余绕过；迁移/IPC/supervisor 代码复核通过；仅文档/契约旧路径残留待改 |
| 4 | 文档/契约与路径残留复核（独立 agent） | BLOCK → 已修复 | 修复 utility `README.zh.md`/`AGENTS.md`/`Sources/CLI/AgentRunner.swift`/`Sources/Scanner/Graph/GraphScanner.swift`/`default-config.yaml` 旧项目图路径；gateway `README*.md`、`core/observability.py`、`core/conventions.py`、`cli/runtime_contracts.py` 与 `contracts/{observability,conventions,graph-protocol}.json` 同步；utility `Sources/Gateway/*.json` 副本一致 |
| 5 | 文档/契约最终复核（独立 agent） | BLOCK（6 项残留）→ 已修复并静态复核通过 | 复核指出 6 项残留（observability `cache/graph.log` 表述、graph-protocol `project_config`/`refresh_lock`、README `GATEWAY_PROJECT_DIR` 语义、`.agent/memory/INDEX.md`）；已全部修复并复跑 `gen-contracts.py --check`、`check-contracts.py`、gateway `--check-contracts`/`--check-config-schema`、两仓契约 `cmp` 全通过，旧路径 grep 仅余“旧项目不迁移”历史说明 |

## 验证命令（最终树）

- gateway：`.venv/bin/python -m unittest discover -s tests -q` → `Ran 2129 tests ... OK (skipped=1)`；`ruff format --check`/`ruff check src tests`/`mypy src`/`--check-contracts`/`--check-config-schema`/`check_overfitting.py` 退出 0。
- utility：`bash scripts/run-tests.sh` → 350 tests 0 failures，9/9 门禁通过；`bash scripts/e2e-settings.sh` 退出 0；`python3 scripts/gen-contracts.py --check`、`scripts/check-contracts.py`、`scripts/check-data-contract.py` 退出 0；`python3 scripts/check-overfitting.py` 0 findings。
- VM L3 / 多租户：证据与完整输出见 `../evidence/`（`evidence/final-gates.md` 记录本地 smoke、命令与 `MT_E2E_OK` 摘要；原始日志/输出在 VM 临时目录，未入库）。

## 未决/边界

- 桌面宿主按计划保持本地单租户，不注入 `GATEWAY_TENANTS`；多租户 E2E 在 VM 中使用同一打包 app 安装的 wheel 直启 supervisor/edge/token-proxy（与部署边界一致）。
- 本地 smoke 的 `mcp-summary` 仅使用合成 dummy LLM，未验证真实模型摘要成功写入 `summarize_last_run`（计划 T16 未要求真实 LLM；此前 2026-12-26 已用真实代理验证过摘要链路）。
- 提交/推送：已获用户明确授权（2026-12-26）。
