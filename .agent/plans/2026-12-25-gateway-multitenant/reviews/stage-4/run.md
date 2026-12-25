# 阶段 4 实跑与隔离 E2E

## 隔离多租户 E2E

```bash
cd <repo-root>/agent-gateway
PYTHONPATH=src .venv/bin/python scripts/e2e_multitenant_scope.py --isolated
```

结果：退出码 0，输出 `E2E_MULTITENANT_OK`。场景摘要：

| 场景 | 结果 |
| --- | --- |
| 同租户多用户隔离 | `alice_personal`/`bob_isolated`/`alice_authorized`/`global`/`cross_tenant` 全 true |
| 未授权 global | `global_denied=true` |
| 项目白名单与越界 | `denied_escape`/`cross_tenant`/`profile`/`secret_rejected` 全 true |
| LLM profile | 本地 stub 收到 `acme-model` 与 `Bearer` 测试 key，`text/model/key=true` |
| 旧配置降级 | v1 `includes`/`languages` 读取，`default_profile=true` |
| v11 迁移 | `pre-v12` 备份、默认 scope 回填、`migrate_memory_scope.py --dry-run` rc=0 |
| 角色进程 | JWT 双租户真实启动，`ok=true`、`cross_tenant_rejected=true` |
| 日志扫描 | 密钥与正文均未出现 |
| 清理 | 临时目录移入 Trash，`temp_exists=false` |

## 角色进程 JWT E2E

`scripts/e2e_dual_tenant.py`：两租户各两个用户令牌（alice/bob、carol/dave），health 与 status 均 `ready/ok`、租户身份正确；跨租户令牌请求返回 401/403；进程终止后 socket/lock 无残留。

## utility 实跑

`swift build`、`run-tests.sh`（328 tests, 0 failures）、`e2e-settings.sh`（coverage 125/125、roundtrip ok、生产配置哈希未变）、契约 17 项、`gen-contracts.py --check` 8 生成器、`check-doc-contracts.py` 全部通过。
