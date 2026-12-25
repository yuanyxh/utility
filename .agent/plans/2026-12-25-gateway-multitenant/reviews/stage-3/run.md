# 阶段 3 实跑

## 实跑脚本

临时脚本 `/tmp/stage3_run.py` 在隔离临时目录创建租户 `agent-gateway.yaml`（legacy 与 `corp` profile）、项目 `.agent-gateway/config.json`（v2 `providerProfile=corp`）、登记项目并启动本机 HTTP stub 接收 LLM 请求；同时执行 `agent-gateway --check` 子进程。

## 输出

```json
{"registered_project": "demo", "entry_scope": "personal:acme:alice", "denied_outside": true, "llm_text": "pong", "llm_endpoint": "http://127.0.0.1:54383/v1/chat/completions", "llm_model": "corp-model", "received": [{"path": "/v1/chat/completions", "model": "corp-model", "auth": "Bearer corp-key"}], "proxy_profile": "corp", "cli_check_rc": 0}
```

- 退出码 0；未登记外部路径返回 `project_path_denied`（日志 `reason=path_not_registered`）。
- 显式 profile 请求命中 `corp` profile 的 endpoint/model/key。
- proxy 按项目配置解析 profile 为 `corp`。
- 隔离 HOME 下 CLI `--check` 退出码 0。

## utility 实跑与门禁

```bash
swift build
python3 scripts/gen-contracts.py --check
python3 scripts/check-contracts.py
bash scripts/run-tests.sh
bash scripts/e2e-settings.sh
python3 scripts/check-doc-contracts.py
```

结果：`Build complete!`；`gen-contracts ok (8 generators)`；`contracts ok (17 checks)`；`Executed 328 tests, with 0 failures`；`E2E passed`（`coverage: 125/125`、`roundtrip: ok`、生产配置哈希未变）；`doc-contracts ok (23 files, 6 checks)`。
