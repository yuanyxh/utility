# 阶段 4 VM 全量 E2E

## 环境

- VM `utility-env`，归档 `agent-gateway-stage4.tar.gz`（`src tests contracts scripts pyproject.toml`，SHA-256 `752a5324f1b671b965c118f408b56f547476f4083e7a65078fb807730c11099e`）。
- 隔离解包目录 `~/stage4-gateway`，使用 VM 本地 Python 与 `~/stage0-deps`。

## 执行

```bash
NO_PROXY="*" no_proxy="*" PYTHONPATH=src:$HOME/stage0-deps \
  $HOME/.local/python312/python/bin/python -m unittest \
  tests.test_multitenant_scope_matrix tests.test_project_registry \
  tests.bruteforce.test_stage3_project_llm tests.bruteforce.test_stage4_soak
```

结果：`Ran 22 tests in 0.558s` / `OK`。VM 未安装 `uvicorn`，真实角色进程 E2E 在主机隔离环境执行并通过（见 `run.md`）。

## 清理

VM 解包目录移动到 `~/.Trash/stage4-gateway-20261225221241`，归档移动到 VM `~/.Trash/`；`lume stop utility-env` 返回 `VM stopped successfully`。主机临时归档日志移动到 `~/.Trash/stage4-temp-20261225`。
