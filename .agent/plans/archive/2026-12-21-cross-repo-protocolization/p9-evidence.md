# P9 验收证据（TST-07）

## 结论

P0-P9 两仓改动未提交、未推送；L1/L2 门禁与 VM L3 快照迁移通过，待在用户检查门 J 复核。

## 审查与修复

- 第一轮：独立子代理审查 utility 正确性与跨仓契约/规则一致性，发现快照恢复条件、pending 恢复、Qdrant 路径改写格式、配置 schema 通配符、生成器静默回退、过拟合白名单、文档残留等问题，已逐项修复。
- 第二轮：独立子代理复核修复结果，补修 Setup 按钮禁用、导入顺序（外部目录先于快照恢复）、pending 标记、`restoreViaServer` 成功判定、host env 扫描范围、生成器必填字段与文档顺序。
- gateway 侧：两轮自审与独立子代理审查完成；最终 unittest 1439 OK（skipped=1）、ruff 0、overfitting 507 files 0 findings、`--check-contracts`/`--check-config-schema`/隔离 `--check` 0，17 个契约文件字节一致。

## L1/L2 证据

| 范围 | 命令/结果 |
|---|---|
| utility 全量回归 | `bash scripts/run-tests.sh` exit 0：228 Swift tests、16 契约检查、7 生成器、overfitting 526 files 0 findings |
| 设置端到端 | `bash scripts/e2e-settings.sh` exit 0：coverage 127/127、roundtrip ok、72 keys schema 覆盖、14 分类渲染、生产配置 hash 未变 |
| 隔离 agent 模式 | `bash scripts/e2e-isolated.sh` exit 0：图初建、watcher 增量、lookup/impact |
| 打包前门禁 | release build exit 0；`check-contracts`/`gen-contracts --check`/`check-api-paths`/`check-architecture`/`gen-l10n --check`/`check-l10n-contract`/`check-overfitting` 全部 exit 0 |
| 契约同步 | `Sources/Gateway/*.json` 17 文件与 `../agent-gateway/contracts` 字节一致 |

## L3 虚拟机隔离证据

- 环境：Lume `utility-env`，临时 HOME 与仓库外合成 Qdrant（`knowledge_base` 2 点、`mem0` 1 点、`mem0_archive` 1 点），未触碰生产配置/数据/凭据。
- 步骤与结果：
  1. `utility archive-check --export --scope memory` 生成含 `data/snapshots/memory` 的归档（manifest complete、point_count=4）。
  2. 目标隔离 HOME `archive-check --import --qdrant-destination` 恢复成功，Qdrant 点数与集合一致（`knowledge_base=2`、`mem0=1`、`mem0_archive=1`），`config.yaml` 的 `mcp.qdrantPath` 更新为目标目录。
  3. 篡改 manifest embedder 后导入被拒绝（embedder mismatch），目标目录未写入。
  4. 篡改 manifest status 为 `incomplete` 后导入被拒绝（snapshotIncomplete）。
  5. gateway `memorySnapshot validate --source-dir` 返回 `{"ok": true, "status": "validated", "point_count": 4}`。
- VM 证据目录：`/tmp/proto-e2e-svc-*`（VM 内一次性临时目录）。

## 服务级端到端证据（VM 隔离 HOME）

同一台 VM 中以隔离 `HOME` 与合成 Qdrant（4 点）执行 `utility` CLI → gateway 服务链路：

1. `utility setup-check --root <隔离配置目录>` 生成 `agent-gateway.yaml`，校验 `server.mcp.port=19101`、`memory.qdrantPath`、`memory.embedder.model`、`server.proxy.classifierModel` 均与宿主配置一致。
2. 启动 gateway `agent_gateway.services.mcp.server`（`PYTHONPATH` 为 gateway 源码、`GATEWAY_HOME`/`GATEWAY_CONFIG` 指向隔离目录），`/health` 返回 `status=ok`、`service=demo-mcp`。
3. `GET /api/memory/schedules` 返回 `ok=true` 且含 4 条调度；`POST /api/prompts/reload` 返回 `ok=true`。
4. `POST /api/memory/snapshot/export` 成功导出 4 点快照，`manifest.status=complete`；离线 `memorySnapshot validate` 返回 `ok=true`、`status=validated`、`point_count=4`。
5. 启动 gateway `agent_gateway.services.proxy.token_proxy`，`/health` 返回 `status=ok`。

上述结果证明宿主配置能实际驱动 gateway 服务、HTTP 端点与记忆快照导出校验；GUI 进程本身在 VM 中未能启动（无已登录 Aqua 会话，`open` 返回 `RBSRequestErrorDomain Code=5`），因此不将 GUI 路径计入 L3。

## 未达 L3 / 待用户验证

- GUI 首启导入向导交互与宿主进程内自动拉起 MCP/proxy 服务（VM 无已登录 Aqua 会话，宿主 app 无法启动；服务级链路已用手工启动 gateway 模块验证）。
- Token proxy 经真实上游与真实模型的转发内容正确性（已验证服务启动与 `/health`，未接真实上游/凭据）。
- 真实签名 DMG 打包（`package-utility.sh` 需签名身份，本次只跑打包前 L2 门禁与 release build）。
- 使用真实模型/外部凭据的 embedding、检索与代理转发（本次仅用合成向量与离线数据）。
