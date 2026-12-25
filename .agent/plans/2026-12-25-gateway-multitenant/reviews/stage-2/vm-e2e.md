# 阶段 2 VM 隔离端到端验证（2026-12-25 UTC+8）

在独立虚拟机 `utility-env` 上复跑阶段 2 新增测试、认证测试与暴力测试全部通过，验证后已清理临时目录并停止 VM。

## 环境

- 虚拟机：`utility-env`（macOS 虚拟机，独立磁盘与 HOME，无生产凭据与数据）。
- Python：VM 内 `~/.local/python312/python/bin/python`，依赖目录 `~/stage0-deps`。
- 传输包：`/tmp/stage2-gw.tgz`（最终源码，含 `src tests contracts scripts pyproject.toml`），SHA-256 `a10ea060ac4d97a9331f51ab9bed2b6d5b133202c35cfacc6a95746ac803a9da`。
- 隔离目录：VM 内新建 `~/stage2-final-run-<时间戳>` 解压源码，不触碰已有目录。

## 执行命令与结果

```bash
cd ~/stage2-final-run-20261225212618
PYTHONPATH="src:$HOME/stage0-deps" "$HOME/.local/python312/python/bin/python" -m unittest \
  tests.test_consolidation_scope tests.test_network_layers \
  tests.test_process_state_isolation tests.test_proxy_multiuser \
  tests.test_retrieval_modes tests.test_auth_jwt \
  tests.bruteforce.test_stage2_layers_runtime
```

```text
Ran 53 tests in 2.674s
OK
```

## 边界说明

- VM 的 `stage0-deps` 不含 `uvicorn`，`tests.test_edge_server`（既有的 edge 导入无副作用测试）未纳入 VM 套件；它在主机全量 `Ran 1985 tests` 中通过。
- VM 测试使用临时目录与本地 SQLite，不访问生产配置、Qdrant 或网络凭据。

## 清理

- VM 内临时目录、传输包与执行脚本移动到 `~/.Trash/`，验证 `ls ~` 无 `stage2`/`run_stage2` 残留（输出 `VM_CLEAN`）。
- 执行 `lume stop utility-env`，VM 状态恢复为 `stopped`。
- 主机侧临时脚本、源码包与临时目录按废纸篓规则清理（见提交说明与 `run.md`）。

## 结论

阶段 2 在 VM 隔离环境的自动化套件验证通过（L2）。
