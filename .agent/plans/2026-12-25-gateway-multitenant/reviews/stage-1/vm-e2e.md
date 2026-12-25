# 阶段 1 VM 隔离端到端验证（2026-12-25 UTC+8）

在独立虚拟机 `utility-env` 上复跑阶段 1 隔离与回归套件全部通过，验证后已清理临时目录并停止 VM。

## 环境

- 虚拟机：`utility-env`（macOS 虚拟机，独立磁盘与 HOME，无生产凭据与数据）。
- Python：VM 内 `~/.local/python312/python/bin/python`，依赖目录 `~/stage0-deps`。
- 传输包：`/tmp/stage1-gw-final.tgz`，SHA-256 `d4739c5d149a10eb6f325964075e34b501dca603bee39961fb3fdfe01284e282`。
- 隔离目录：VM 内新建 `~/stage1-final-run` 解压源码，不触碰已有目录。

## 执行命令与结果

```bash
PYTHONPATH=src:$HOME/stage0-deps $HOME/.local/python312/python/bin/python -m unittest \
  tests.test_scope_resolver tests.test_tenant_multi_user tests.test_ipc_scope \
  tests.test_memory_scope tests.test_memory_scope_isolation \
  tests.test_retrieval_scope_isolation tests.test_cold_scope_isolation \
  tests.test_profile_multi_user tests.bruteforce.test_stage1_scope_isolation
```

```text
Ran 67 tests in 1.871s
OK
```

## 清理

- VM 内临时目录与传输包移动到 `~/.Trash/stage1-final-run-20261225175536` 与对应 `.tgz`，未执行物理删除。
- 执行 `lume stop utility-env`，VM 状态恢复为 `stopped`。
- 主机临时目录与脚本按废纸篓规则清理（见提交说明与 `run.md`）。

## 结论

阶段 1 在 VM 隔离环境的自动化套件验证通过（L2）。
