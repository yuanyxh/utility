# 阶段 3 可观测性验收

## 新增事件与字段

- `llm_profile_resolved`：渠道 `server`，记录 `profile`、`tenant_id`、`model`，不记录密钥与 endpoint。代码位置：`agent-gateway/src/agent_gateway/llm/client.py`（`_log_profile_resolved`）、`services/proxy/proxy_state.py`（`_log_profile`）。
- `project_path_denied`：渠道 `graph`，记录 `reason`（`path_empty`/`path_invalid`/`path_not_absolute`/`path_escape`/`path_not_registered`/`registry_corrupt`/`registry_invalid`）、`tenant_id`，不记录路径正文。代码位置：`core/project_registry.py`（`_log_denied`）。
- `contracts/observability.json` 已由 `--export-contracts` 重导；`llm_profile_resolved` 可选字段包含 `model`，`project_path_denied` 字段与发点一致。

## 验证命令与结果

```bash
cd <repo-root>/agent-gateway
.venv/bin/agent-gateway --export-contracts
.venv/bin/agent-gateway --check-contracts
.venv/bin/agent-gateway --check-config-schema
```

结果：`contracts ok`、`config schema ok`。

单元测试 `tests/test_llm_routing.py::test_profile_resolution_logs_without_secrets` 断言日志含 `llm_profile_resolved` 与模型名、不含 `fast-key` 与 `fast.example`；暴力测试 `tests/bruteforce/test_stage3_project_llm.py::test_llm_profile_fuzz_no_secret_or_endpoint_leak` 断言 env 密钥不出现在日志与 target 摘要。

实跑 `/tmp/stage3_run.py` 输出：

```json
{"ts": "2026-12-25T13:55:35.450Z", "msg": "project_path_denied", "event": "project_path_denied", "reason": "path_not_registered", "tenant_id": "acme"}
```

结论：新增事件已进入契约且脱敏断言通过；未发现敏感字段泄漏。
