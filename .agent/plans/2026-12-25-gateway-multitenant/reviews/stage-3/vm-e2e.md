# 阶段 3 VM 隔离 E2E

## 环境

- VM：`utility-env`，`lume run utility-env --detach --display none`，SSH `lume@192.168.64.14`。
- 归档：`agent-gateway-stage3.tar.gz`，大小 87M，SHA-256 `e1deebd226c8e0935b0e298187e8e516e362c80512df960856b763428ec5f405`。
- 包内容：`src tests contracts scripts pyproject.toml`（未包含生产配置与凭据）。

## 执行

在 VM `~/stage3-gateway` 解包后执行：

```bash
NO_PROXY="*" no_proxy="*" PYTHONPATH=src:$HOME/stage0-deps \
  $HOME/.local/python312/python/bin/python -m unittest \
  tests.test_llm_routing tests.test_project_registry \
  tests.test_project_refresh_handlers tests.bruteforce.test_stage3_project_llm
```

结果：`Ran 22 tests in 2.001s` / `OK`，包含 LLM profile 路由、项目注册表、刷新处理器与阶段 3 暴力测试。

## 清理

阶段 3 解包目录已移动到 VM `~/.Trash/stage3-gateway-20261225215707`，归档移动到 VM `~/.Trash/`；`lume stop utility-env` 返回 `VM stopped successfully`。
