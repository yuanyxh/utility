# 最终验证证据（2026-12-26）

## 门禁

| 仓库 | 命令 | 结果 |
|---|---|---|
| agent-gateway | `.venv/bin/python -m unittest discover -s tests -q` | rc 0；`Ran 2129 tests in 69.736s`；`OK (skipped=1)` |
| agent-gateway | `.venv/bin/ruff format --check` / `.venv/bin/ruff check src tests` | rc 0；699 files formatted；All checks passed |
| agent-gateway | `.venv/bin/mypy src` | rc 0；259 source files |
| agent-gateway | `.venv/bin/python -m agent_gateway.cli.minod --check-contracts` / `--check-config-schema` | rc 0；contracts ok / config schema ok |
| agent-gateway | `python3 scripts/check_overfitting.py` | 0 findings（684 files） |
| utility | `bash scripts/run-tests.sh` | rc 0；350 tests 0 failures；9/9 检查通过（含检查动态访问、架构、契约、过拟合） |
| utility | `bash scripts/e2e-settings.sh` | rc 0；E2E passed |
| utility | `python3 scripts/gen-contracts.py --check` / `scripts/check-contracts.py` / `scripts/check-data-contract.py` | rc 0；8 generators ok / 17 checks ok / 20 data files match |
| utility | `python3 scripts/check-overfitting.py` | 0 findings（644 files） |
| 两仓 | `cmp` 18 个契约 JSON 与 utility `Sources/Gateway/` | 全部一致 |

## VM L3：真实打包 app local 全路径 smoke

- 产物：`package-utility.sh` 退出 0，生成 `Utility-1.3.43.app`（DMG `Utility-1.3.43.dmg`）；宿主/VM 二进制 SHA-256 `372e4a352e8abd27d5d4fd7c189e5c1539de7400641fc0046b1a23d3c1aec2cc`；VM 内 `codesign --verify --strict` 通过。
- 启动：VM `utility-env` 经 GUI 会话 `open -n --env ... /tmp/e2e-mt-app/Utility.app`（隔离 `HOME=/tmp/e2e-mt/home`、`CFFIXED_USER_HOME`、`TMPDIR`）；首启安装包内 wheel（`Installed agent_gateway-0.1.0-py3-none-any.whl`），`MemoryWorker`/`SchedulerWorker`/`GatewayEdge` ready，`/health` 200。
- local 路径：`remember`、`recall`、`memory_get` 通过（`LOCAL_MCP_OK`，memory_id 记录在运行输出）；项目自动登记 `projects.json`（`ws-e2e` → `/private/tmp/e2e-mt/project`）；agent 模式建图写入租户状态目录 `home/.config/utility/projects/cc5ebef34b34be5d/graph.sqlite`（初始 4 symbols/2 edges，watcher 增量 → 8 symbols，`indexer.json` 退出清空）；`project_lookup`（路径与 project_id）、`project_impact`、未登记路径 `project_path_denied` 通过。
- 任务/重启/退出：`e2e-task` cron 每分钟写出 `task.out=task-ok`，`task_state` 表持久化 `e2e-task`/`mcp-summary`；重启 app 后 wheel 已安装复用、服务正常、任务不重复触发（仅按 cron）；`osascript quit` 日志显示 proxy/mcp/children stopped，进程数 0。
- 证据：`evidence/home/.cache/utility/debug.log`、`server-memory-worker-local.log`、`server-gateway-edge-local.log`、`work/task.out`、`home/.config/utility/projects.json`、`work/mcp_probe.py`。
- 环境说明：首次运行隔离 HOME 未复制 `Qdrant/bm25` 缓存导致 recall 触发模型下载阻塞并引发健康看门狗重启；从宿主预取同源 `Qdrant/bm25` 缓存到隔离 fastembed 目录后重启，服务无重启、local MCP 全路径通过。未改业务代码。

## VM 多租户 JWT E2E

- 脚本：`evidence/work/mt_e2e.py`；执行同一打包 app 安装到 VM 隔离 HOME 的 venv wheel，直启 supervisor（两租户 memory/scheduler worker）、edge（127.0.0.1:19101）、token-proxy（19102，上游 mock 19200、页面 mock 19201）；合成租户 `tenant-a`/`tenant-b`、用户 `user-a`/`user-b`，JWKS 位于各自租户 root。
- 输出：`evidence/work/mt_e2e.out`：
  `MT_E2E_OK {"proxy_auth": "ok", "personal_isolation": "ok", "project_scope": "ok", "self_isolation": "ok", "promotion": "ok", "metrics_trace": "ok", "worker_isolation": "ok", "jwks_rotation": "ok", "ipc_pool_concurrency": "ok"}`
- 覆盖：token-proxy 无 token/无效 Authorization/伪造 Bearer/无 header/tenant header 不一致均 401，合法 JWT `/usage/summary` 与 `/open/v1/chat/completions` 200 并转发 mock 上游；个人 scope 跨用户/跨租户不可见；共享项目 scope（`tenant:tenant-a`）只读 JWT 写入 `scope_forbidden`、显式 `writable_scope_ids=null` 零写、可写 JWT 写入并跨用户可读、无共享授权读取 `scope_forbidden`、跨租户项目路径 `project_path_denied`；两用户共享 scope `anchor_get("self")` 实体 ID 不同且互不可见 + 安装包内真实 store/anchors 事实隔离探针 tea/coffee；promotion 非 admin 403、admin 200 且 `promotion_audit` 落库；metrics auth denied 计数按租户隔离、edge trace 文件按租户 root 隔离、memory worker trace 查询按租户/scope 过滤；supervisor 杀死 tenant-a memory worker 后仅 tenant-a 重启、tenant-b memory/scheduler PID 不变，单租户 worker 遇多租户表 exit 2；JWKS 轮换后 k2 token 被接受、tenant-b 仍用旧 JWKS 正常；并发多用户/多租户 MCP 调用隔离通过。
- v13 迁移：把 `tests/test_schema_v13_migration.py` 放入 VM 用安装包 venv 运行 → 6 tests OK（冲突合并、可归属共享 self 重建、幂等续跑、个人旧 ID/备份、不可归属降级、邮箱用户 personal owner）。
- 日志：`evidence/mt/{edge,proxy,supervisor}.log`、`evidence/mt/cache/*.log`。
- 清理：VM 进程 0、19101/19102/19200/19201 无监听；`/tmp/e2e-mt*` 移入 VM 废纸篓；VM 自动登录配置撤销（无 `autoLoginUser`、无 `/etc/kcpassword`）；`lume stop utility-env` 成功；宿主临时产物 `trash` 清理；未触碰生产配置/数据/进程。
