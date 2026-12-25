# 架构观察项 Review 闭环记录（2026-12-24）

四项架构观察项（gateway 单进程职责聚合、双写无对账、导入期配置快照、WorkspaceManager 大对象）已按总纲计划一次做齐；原闭环记录中的未闭合项已全部关闭，并完成第二轮独立复核、并发/续租修复与隔离 GUI 交互验证。

## 四项观察项结论

- 单进程职责聚合：拆分为 `memory-worker`、`scheduler-worker`、`gateway-edge`、`token-proxy` 四角色；旧单进程入口 `services/mcp/server.py`、`server_app.py`、`server_rest.py`、`server_rest_api.py` 与脚本 `scripts/server.py`、`scripts/minod.py` 已移除，`services/mcp/` 仅保留工具处理器与共享注册表。
- 双写无对账：主存储 Qdrant 为事实源，SQLite 图投影通过 outbox-first、租约、tombstone、扫描/孤儿隔离、对账调度与恢复后自动对账收敛；投影字段按来源键集合清理且保留图本地字段。
- 配置导入期快照：`core.settings`、`core.embedder`、proxy/quality/summarize、检索、记忆、脚本与 CLI 均改为调用期按 `TenantContext` 解析；`tests/test_config_reload_guard.py` AST 守卫覆盖相关路径。
- WorkspaceManager 大对象：拆分为 `WorkspaceCoordinator`、`WorkspaceDocumentController`、`WorkspaceSessionRuntime`、`WorkspaceMeshService`、`WorkspaceWindowRouter`、`WorkspaceState` 等组件，旧 `WorkspaceManager.swift` 已移除。

## 原未闭合项关闭情况

| 项目 | 处理结果 |
| --- | --- |
| 共享 Qdrant 服务模式 | 新增 `memory.qdrantUrl`/`memory.qdrantApiKey`（env `QDRANT_URL`/`QDRANT_API_KEY`）与租户命名空间 `t_<slug>_<sha256(tenant_id NUL root)[:8]>`；快照/重建限定当前租户 collection；契约与双仓文档已同步 |
| 扫描 finalize、单点复查、历史清理、reconcile 调度 | 收尾在单事务内提交孤儿状态与扫描完成标记；保留单点复查、`prune_history`、`projection_reconcile`/`projection_scan` 调度任务 |
| 投影局部记录清理与 cold importance | 按上次来源键集合清理主存储已删除字段并保留图本地字段；状态投影不再误删已拥有边；恢复 active 清理陈旧入向 supersedes；cold importance 随写入与投影透传 |
| `_episode_edges` 性能 | schema v11 新增表达式索引 `idx_nodes_episode`（升级前 `pre-v11` 备份）；drain 每批复用一个图数据库连接 |
| 同租户并发扫描互斥 | `memory_projection_state` 增加 `projection.scan_lease`（owner + TTL，原子 acquire/renew/release）；`scan_primary`/`scan_pages` 持租约，冲突返回 `status=busy` 与 `lease_holder`；`maintenance_projection_scan` 全轮次持租约 |
| 长任务租约续期 | drain 每个任务执行期间由 `_LeaseHeartbeat` 后台线程按租约间隔续租，任务超过 300 秒仍保持租约；异常后到期才可被其他 worker 接管 |
| `schedule_status` 跨进程 | scheduler-worker 持久化到租户 `data/scheduler_state.sqlite`，`/api/memory/schedules` 合并持久化快照 |
| 快照恢复后对账 | 恢复成功后自动执行 `projection.reconcile_once`，结果写入响应 `reconcile` 字段 |
| token-proxy/summarize/minod/CLI 租户化 | 配置按租户上下文解析，usage/quality 路径按租户隔离；CLI/worker/proxy 环境注入租户身份，minod 端口与状态按租户读写 |
| 旧单进程 MCP 模块/脚本 | 旧入口与脚本已移除；工具处理器保留为共享注册表实现，并已更新文档说明 |
| Swift Watchdog 并发与测试 | 新增 `HealthWatch`/`LockedFlag`，消除 Swift 6 捕获警告并补专项测试 |
| 隔离端到端验证 | `scripts/e2e_roles.py`、`scripts/e2e_dual_tenant.py` 与原生 AX 驱动的隔离 GUI 交互验证均已执行 |

## 独立复核与修复

完成两轮独立只读复核，发现并修复：

- 状态投影删除 `supersedes`/`episode`/`derived_from` 出向边：改为保留已拥有边，仅在恢复/非 superseded 状态清理入向 supersedes。
- 扁平 Qdrant payload 投影丢失 `metadata.status`：hot/cold 投影统一回写 `status`。
- 按层子集扫描误删其他层孤儿：仅处理本次扫描层，保留跨层孤儿轮次；`orphan_candidates` 统计改为真实候选数。
- 共享 Qdrant 冷层重建 alias 临时 backing、多租户重建全局状态串用：alias/owned backing 纳入候选，重建状态与锁按租户隔离。
- 租约并发：活跃最后尝试租约不再被其他 worker claim 抢占为 quarantine；drain 每任务续租；写路径 `ack/fail` 不覆盖活跃租约；pending 失败不重复计次。
- 同租户扫描并发：新增扫描租约，`scan_primary`/`scan_pages` 冲突返回 `status=busy`，CLI 对 `busy` 返回非零退出码；长任务增加后台心跳续租。
- 共享 Qdrant alias 目标：重建后 collection 名称成为 alias，远端快照导出按实际 collection 过滤会漏掉租户 collection；`_selected_collection_names` 支持 alias 解析并按租户目标名导出，补单测。远端恢复目标为 alias 时直接删除 collection 未移除 alias，导致重建名冲突；`_remove_remote_target` 先删除 alias 再清理 backing，补单测。
- 对账与归档 fail-open：tombstone 非 `PrimaryUnavailable` 异常计入 errors 并继续；归档读取失败视为 `PrimaryUnavailable`。
- 共享 Qdrant 本地租户同 `tenant_id` 不同 root 的 collection 冲突：命名空间哈希纳入 root。
- 运维与契约：`runtime health --json` 补齐通用参数；`/api/runtime/status` 暴露 `qdrant_mode`；UDS 超长回退到 `/tmp/agent-gateway-<uid>/`；`memory.json`/`data.json` 导出共享 Qdrant 配置、命名空间与远端重建/快照范围；utility CLI 读取 `gateway-edge.json`；双仓文档同步。

## 验证记录

- Gateway：`ruff format --check src tests scripts`、`ruff check src tests scripts`、`mypy src`（246 files）、`--check-config-schema`、`--check-contracts` 全通过；`unittest discover` 1826 tests OK（skipped=1）。
- Gateway 隔离 E2E：`scripts/e2e_roles.py` 与 `scripts/e2e_dual_tenant.py` 均 `ok=true`，双租户校验 health/status 身份、跨租户令牌 401、socket/lock 清理。
- Utility：`swift build`、`swift test`（323 tests）、`bash scripts/run-tests.sh`（9 项）、`bash scripts/e2e-settings.sh`、`check-contracts.py`、`gen-contracts.py --check`、`check-doc-contracts.py`、`check-data-contract.py` 全通过。
- 隔离 GUI 交互验证（一次性 HOME 与调试构建）：经原生 AX API 按 PID 打开隔离进程设置窗口；实际点击侧栏 `剪贴板` 分类显示剪贴板字段，点击 `应用` 分类切换 `启动时自动打开终端窗口` 开关 0→1 并点击 `保存`，界面显示 `已保存` 且隔离 `config.yaml` 写入 `showTerminalOnLaunch: true`；发送隔离配置的剪贴板全局热键后出现 312×380 面板窗口，按 Esc 关闭。验证期间生产配置哈希未变化。
- 真实共享 Qdrant 服务演练（隔离临时目录、Qdrant 1.21.0）：双租户各自命名空间 collection 写入合成点；仅导出当前租户 collection；跨租户快照校验被拒绝；删除当前租户 collection 后远端恢复成功且另一租户点数不变；对冷/热 collection 执行远端重建并替换为 alias；重建后再次导出与恢复成功；最终两租户 points 均保持 1。演练发现并修复 alias 目标导致的重建后快照空集合与恢复名冲突两处缺陷。
- 证据分级：配置/Schema/契约/投影/租约与快照逻辑为 L2（单元与故障注入测试）；角色进程拓扑、双租户 HTTP 鉴权与清理、隔离 GUI 设置保存与面板热键、真实 Qdrant 远端快照/重建演练为 L3 隔离演练。

## 验证边界

- 证据范围限于上述命令与隔离环境；真实 Qdrant 演练使用确定性假 encoder 驱动真实 Qdrant 协议，未加载真实嵌入模型，未触碰生产凭据与数据。
