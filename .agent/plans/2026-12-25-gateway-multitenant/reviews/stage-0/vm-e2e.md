# 阶段 0 VM 隔离 E2E（2026-12-25 UTC+8）

## 环境

- VM：`utility-env`（macOS 26.4 arm64，lume，4C/8G，NAT IP `<vm-ip>`）。
- 隔离：仅上传更新后的 gateway 源码/测试与离线 synced `site-packages` 依赖副本；使用 VM 内置 `~/.local/python312/python/bin/python`；无生产配置、无生产数据、无真实凭据，mock JWKS/JWT 在测试内生成。
- 运行方式：`lume run utility-env --no-display --detach`，通过 SSH（expect）执行，结束后清理并 `lume stop utility-env`。

## 执行

```text
cd ~/stage0-gateway
PYTHONPATH=src:~/stage0-deps ~/.local/python312/python/bin/python -m unittest \
  tests.test_principal_scope tests.test_schema_v12_migration \
  tests.test_project_config tests.test_auth_jwt \
  tests.test_tenant_startup_security tests.bruteforce.test_stage0_auth_migration
Ran 54 tests in 1.471s
OK
```

```text
cd ~/stage0-gateway
PYTHONPATH=src:~/stage0-deps ~/.local/python312/python/bin/python -m unittest tests.test_mesh_api
Ran 24 tests in 0.093s
OK
```

合计 78 tests OK（L2 隔离环境行为验证）。

## 清理

- VM 内 `~/stage0-gateway`、`~/stage0-deps`、`/tmp/stage0-*.tgz` 已移入 `~/.Trash/stage0-cleanup-<ts>/`；`lume get utility-env` 状态为 `stopped`。
- 宿主 `/tmp` 临时打包文件为检验产物，不进入仓库。

## 结论

阶段 0 在隔离 VM 中通过全部定向与暴力测试，无生产依赖（L2）。未在 VM 做宿主 Swift 编译（本阶段 Swift 侧由宿主 `swift build` 与 326 tests 验证，L2）；L3 跨进程宿主联动留待后续阶段 VM 全链路验证。
