# P8 零散逻辑按组收口清单

目标：九组零散逻辑各自收口到单一入口，补充回归测试并记录双仓落点。

| 组 | 收口目标 | utility 落点 | agent-gateway 落点 | 状态 |
|---|---|---|---|---|
| 1 配置读取与默认值 | 统一配置/环境投影入口 | `GatewayConfigWriter` 单写 + `PythonScriptRunner.sharedCrossLanguageEnvironment`（base/task 共用） | `core/config` 统一 accessor（env → yaml → default），脚本级 env 收口 15 个 | 完成 |
| 2 路径与运行时常量 | 路径/端口/服务名/health 收敛到 runtime 契约 | `GatewayRuntimeContract` 生成常量；`mcpExpectedService`、`mcpReadySignals`、mesh health/name/caps、proxy health 无 service 字段 | `runtime.json` 导出 `fixed_identifiers`、`services`、`ready_signals` | 完成 |
| 3 进程与服务管理 | 各自单入口 | `ProcessRunner` + `PythonDaemon` + `PortProbe`；`MCPProcessManager`/`TokenProxyManager` 委托 daemon | `core/daemon` + `cli/minod` | 完成 |
| 4 枚举与错误码 | 契约生成常量 | `ProtocolConventions` + 域契约常量（prompt/quality/mesh/schedule/read_attempt/trace） | `conventions.json` 7 命名空间 + 域契约枚举 | 完成 |
| 5 调度任务 | 单调度模块 + 状态可观测 | `InternalTasks` 收口内置任务；`TaskScheduler` 输出 `TaskStatusSnapshot`（字段与状态对齐 contract） | `/api/memory/schedules` 与 `schedule_status.py` | 完成 |
| 6 日志与 trace | 统一字段与 trace 入口 | `GatewayClock.timestamp/traceID`，`debugLog` 改 UTC；trace 常量来自 `ProtocolConventions.Trace` | 日志/trace 字段契约化，时间统一 UTC | 完成 |
| 7 契约生成与校验门禁 | 单注册表/单校验入口 | `scripts/gen-contracts.py` 7 个生成器；`scripts/check-contracts.py` 16 项；`contract_checks.py` 单模块 | `contracts.py` 单 registry + `--export-contracts`/`--check-contracts` | 完成 |
| 8 传输客户端 | 请求/错误映射共享全局信封 | `HTTP` + `GatewayErrorEnvelope`；`MeshClient` 路径/默认值/信封用生成常量；quality `filterTypes` 归一化按契约 | REST/Mesh 路由规格化，quality/prompts/reload 契约 | 完成 |
| 9 存储与归档 | 读写/快照入口收口，Qdrant 入契约 | `MemorySnapshotService`/`MemorySnapshotValidator`；归档导出/校验/恢复、Setup 延迟恢复、`archive-check` | `snapshot.py` 快照导出/校验/恢复 CLI 与 `/api/memory/snapshot/*`，`data.json`/`memory.json` 归档标记 | 完成 |

验证（2026-12-21）：utility `bash scripts/run-tests.sh` 全绿（228 Swift tests、契约 16 项、7 生成器、overfitting 440 files 0 findings）；`bash scripts/e2e-settings.sh` 通过；gateway 回执全量 unittest 1427 OK、ruff 0、`--check-contracts`/配置 schema 通过。
