# 阶段 4 可观测性验收

## 事件与日志扫描

- 隔离 E2E 脚本 4 生成独立临时 `HOME`/`GATEWAY_HOME`/`GATEWAY_CACHE`，运行真实角色进程后扫描全部 `*.log`，断言测试密钥 `STAGE4_SECRET_KEY` 与记忆正文标记 `STAGE4_PRIVATE_BODY` 均不出现（`logging.no_secret=true`、`logging.no_body=true`）。
- `e2e_dual_tenant.py` 在 JWT 模式下输出 `scope_resolved`、`auth_denied`/`invalid_token` 事件，无 JWT 原文；跨租户请求返回 401/403。
- 既有事件契约 `contracts/observability.json` 未新增阶段 4 发点，`--check-contracts` 通过。

## 验证

```bash
cd <repo-root>/agent-gateway
PYTHONPATH=src .venv/bin/python scripts/e2e_multitenant_scope.py --isolated
```

结果：`E2E_MULTITENANT_OK`，退出码 0；`logging`、`role_processes` 场景均为 true。

结论：日志脱敏与跨租户拒绝事件在隔离 E2E 中可观测且通过；证据等级 L2/L3。
