# Python 运行时（PythonScriptRunner / PythonDaemon / GatewayProcessSupervisor / 日志）

> Python 源码在独立仓 `agent-gateway`（`src/agent_gateway/`）；本仓只有 Swift 宿主与打包时的 wheel。 进程一律按模块名启动（`GatewayEntry`），不再有脚本路径。

### 多角色监督（C7）
- `GatewayEntry` 含 `gatewayEdge` / `memoryWorker` / `schedulerWorker`（及 tokenProxy / summarize / graphIndexer / memorySnapshot），入口与 `contracts/entries.json` 对齐
- `GatewayProcessSupervisor`（`Sources/MCP/GatewayProcessSupervisor.swift`）按 `memory-worker → scheduler-worker → gateway-edge` 启动；每角色独立 `PythonDaemon` 崩溃重启上限/延迟；聚合状态含 `degraded`（edge 运行但 worker 异常）；`stopAndWait()` 并发停止全部角色并等待退出
- `PythonDaemon.Config` 角色参数：entry、HTTP port 或 UDS socketPath、readySignals、expected service、stopTimeout、environment 闭包；健康探测抽象为 `PythonHealthProbe`（HTTP、UDS JSON 帧 IPC、可注入测试实现）
- `MCPProcessManager` 持有 supervisor，经其暴露聚合 State 并通过 EventBus 广播；端口探测/状态文件服务名为 `gateway-edge`
- worker 使用本地租户 `<tenant_root>/run/<role>.sock`；候选路径 UTF-8 字节数超过 100 时，Python 与 Swift 同算法回退到 `/tmp/agent-gateway-<uid>/<role>-<sha256(tenant_id + "\0" + tenant_root)[:12]>.sock`（`services/ipc/transport.py` 的 `socket_path` 与 `MCP/GatewayProcessSupervisor.swift` 的 `GatewaySocketPath.derive`）；宿主通过共享 `tenantEnvironment()` 在 `baseEnvironment()` 与 `taskEnvironmentOverrides()` 两处注入 `GATEWAY_TENANT_ID` / `GATEWAY_TENANT_ROOT` / `GATEWAY_USER_ID`
- `contracts/runtime.json` 与 `Sources/Core/GatewayRuntimeContract.swift` 由 `scripts/gen-runtime-contract.py` 生成，含角色 service、socket 相对路径、ready signals、stop timeout 与 tenant env 名

> 从 `.claude/CLAUDE.md` 分层迁出（2026-10-18），内容逐字保留。
> 修改对应模块前先读本文件；CLAUDE.md 只保留必须遵守的不变量。

### Python 脚本统一入口（PythonScriptRunner + PythonDaemon）
- **`PythonScriptRunner`**（Sources/MCP/PythonScriptRunner.swift）：所有 py 脚本的 venv 路径（`pythonVenvPath`）、环境变量（`baseEnvironment` 公共路径/租户 + 共享 `MODEL_PROXY_PORT`/`GATEWAY_INTERNAL_TOKEN` + `environment(overrides:)` 脚本专属）、shell 命令构造（`shellCommand`，TaskScheduler .sh 用）统一收束于此；`TokenProxyManager` 提供 `proxyBaseURL` 与 `internalProxyHeaders`，`AppDelegate` 启动与配置重载先启动/重启代理再启动/重启 MCP，保证内部 LLM 请求发往就绪的代理
- **`PythonDaemon`**（Sources/MCP/PythonDaemon.swift）：参数化常驻 Python 进程守护（启动/崩溃重启/健康检查/停止），`MCPProcessManager` 与 `TokenProxyManager` 共用。Config 由 `entry`/`executablePath`/`arguments`/`endpoint`（HTTP port 或 UDS socketPath）/`service`/`readySignals`/`maxRestarts`/`restartDelaySec`/`stopTimeoutSec`/`healthCheckMaxRetries`/`healthCheckIntervalSec`/`environment`/`logTag` 等字段收束——配置重载后 `forceRestart` 无需重建 daemon 即可应用新值；状态经 `onStateChange`/`onMaxRestarts` 回调上报，组合方自行映射自身 State enum 并广播
- ⚠️ **复用进程不留句柄 = 停不掉**（2026-09-21 修复）：冷启动复用健康进程（孤儿）时 `start()` **不设置 `process`**，`stopSync()` 的 `guard let proc = process` 直接 return，`forceRestart()` 因此关不掉孤儿、新 spawn 撞端口（uvicorn 报 `Errno 48` → exit 3），服务静默挂掉且不自愈。现 `forceRestart()` 在 `process == nil`（即复用场景）时调 `terminatePortOccupant()` 按端口清理监听者。清理用 `/usr/sbin/lsof -ti:<port> -sTCP:LISTEN` —— **`-sTCP:LISTEN` 绝不能省**，不带时会把「连接该端口的客户端」一并返回（实测 8613 返回正在走代理的 Clash Verge），照杀即误杀。清理**只放 `forceRestart()`，不进 `stopSync()`**（后者被 `stop()` 共用，波及 app 退出与配置 disabled 两条路径，有跨实例误杀风险）
- ⚠️ **崩溃判据漏掉非零退出码**（2026-09-21 修复）：原先只看 `reason == .uncaughtSignal`，而 Python 未捕获异常 / 端口绑定失败 / 外部 kill 都退化为 `.exit`（非零退出码被忽略）→ 静默置 `.stopped` 且永不重试、不通知；所谓「崩溃自动重启」实际只对 SIGKILL/SIGSEGV 生效。现为 `reason == .uncaughtSignal || terminationStatus != 0`（主动停止由 `isStopping` 提前 return，不误触发）
- ⚠️ **`terminationHandler` 的身份判断必须凌驾于 `isStopping` 之上**（2026-09-21 修复）：`forceRestart()` 的 `stopSync()` 置 `isStopping = true` 后**立刻**调 `launchProcess()`，而后者第一步就把该标志重置回 `false`；等这个由系统在自己队列回调、再被派发回 `lifecycleQueue` 的闭包真正跑起来时，标志早已失效 —— **旧进程的正常关闭被误判成崩溃**，于是每次重载配置凭空多 spawn 一个进程，它撞上仍被占用的端口后进入无限重启循环（实测 784 次、持续 49 分钟）。现为 `if process !== p { return }`，且**必须放在 `if isStopping` 之前**：`process` 已被替换成新进程即说明这次退出属于旧进程；真崩溃时 `process` 仍等于 `p`，判定不受影响
- **崩溃重启前先探测端口，健康则「认领」而非再 spawn**：崩溃分支在延迟重启的闭包里先调 `probeExistingServer()`，命中则 `crashCount = 0` + `state = .running`（日志 `Adopted healthy process after crash`），否则才 `launchProcess()`。理由是新进程撞上被占用端口是「崩溃」最常见的成因，再 spawn 只会重复撞，把一次端口冲突放大成重启风暴
- **端口解析必须缓存，禁止每次访问重新探测**（`PortProbe.swift` + 各 Manager 的 `currentPort`）：探测手段是对 127.0.0.1 做 bind 测试，而服务起来后**自己就占着那个端口**，再探测会跳过它返回下一个（9001→9002 / 8613→8614）。曾把 `port` 写成每次重算的 computed property，后果是运行期任何一次读取都拿到漂移值——`fetchTodaySummary()` 因代理自己占着 8613 而恒打 8614，菜单栏今日用量永远为空；`MCPClient` 则硬编码 9001 兜底，与 `MCPProcessManager` 的自动探测构成两处推导，9001 被占用时所有项目检索请求失败。现修法：公共逻辑收进 `PortProbe`（原先两个 Manager 逐字重复 37 行），`currentPort` 惰性解析一次并缓存，且**显式配置（`port > 0`）始终优先、不走缓存**（用户改配置要能立即生效）
- **PythonDaemon 的并发不变量**：`state`/`crashCount`/`isStopping`/`process` 由 `lifecycleQueue` 独占（`terminationHandler` 由系统在自己队列回调，必须收敛回该队列再读写）；`state` 的 `onStateChange` 回调统一 `DispatchQueue.main.async` 投递（消费方要更新菜单栏 UI）；`healthCheckTimer` 在主线程 runloop 上创建与失效
- **健康判据是纯函数 `isHealthyBody(_:service:)`**：复用探测（`probeExistingServer`）与轮询检查（`checkHealth`，`@MainActor` + async/await）共用同一判据。`status` 必须为 `ok`；`ready` 为可选字段，出现且不为 `true` 时拒绝——token-proxy 的 `/health` 契约只返回 `{"status":"ok"}`，不能统一强制 `ready == true`（否则 token-proxy 启动后会被 watchdog 判不健康并重启至上限）
- **MCPProcessManager**：多角色服务业务编排——持有 `GatewayProcessSupervisor`，聚合 memory-worker / scheduler-worker / gateway-edge 状态并经 EventBus 广播；端口复用探测、python 预检与崩溃通知在此收口
- 就绪检测：各角色按自身契约使用 UDS `health` 或 HTTP `/health` 探测；可配置 stderr readySignals 超时，未按时就绪会终止并重启；token_proxy 静默启动直接健康检查
- 健康 watchdog：首次就绪后进入稳态检查，连续失败触发角色重启；`terminationHandler` 处理真实崩溃，`isStopping` 防止 `stop()` 误触重启
- Python venv 路径 `~/.config/utility/mcp-venv/bin/python3`
- **健康检查必须 `async/await` + `@MainActor`**，不能用 `DispatchSemaphore`（阻塞主线程导致 URLSession 回调死锁）
- ⚠️ **env 有两个注入点，新增非配置面跨语言 env 必须两处都加**：一是 `baseEnvironment()`（MCP 服务与 token 代理进程消费），二是 `.sh` 任务的 `taskEnvironmentOverrides()`（经 `shellCommand(environmentOverrides:)`）。后者**刻意不消费 `baseEnvironment()`**（`.sh` 走 `/bin/bash -c`，把继承环境与代理设置内联进命令串既污染又可能因值含空格而截断）。配置面键统一由 gateway `core.config` 按显式 env → `agent-gateway.yaml` → 调用方默认解析，宿主不再注入 config-surface env；仍由宿主注入的环境变量见 `contracts/env.json` 与 `contracts/runtime.json`。漏掉第二处的症状是「服务进程里配置生效、定时任务里静默回退默认」（历史 `AI_LLM_TIMEOUT` 与 `GATEWAY_LANG` 事故）
- 共享跨语言 env 新增 `MODEL_PROXY_PORT`（当前代理监听端口）与 `GATEWAY_INTERNAL_TOKEN`（进程内随机生成、仅运行时共享，不落盘）；`sharedCrossLanguageEnvironment()` 同时供 `baseEnvironment()` 与任务 `.sh` 覆盖使用。
- **契约校验统一收口到 `scripts/check-contracts.py` 与 `contracts/runtime.json`/`env.json`**：宿主 `check_contracts` 检查 runtime 的注入点/健康/端口/env 与 `GatewayEntry` 一致，gateway `--check-contracts` 校验导出契约；第 3 组仍断言实际注入点而非源码出现名字，豁免需写明理由（`PATH` 系统提供；`EMBED_QUERY_CACHE_SIZE` 是内部调优值）。
### 共享 Python 日志模块（log_utils.py）
- 多角色日志按 `GATEWAY_LOG_ROLE` 与租户后缀写入 `~/.cache/utility/<role>-<tenant>.log`，本地租户为 `local`；各角色 `main()` 在导入业务模块、初始化日志之前先设置 `GATEWAY_LOG_ROLE`，保证启动期错误也落入对应角色日志
- 禁止 StreamHandler（pipe buffer 死锁），TimedRotatingFileHandler midnight 轮转 30 天
- 各角色入口与 summarize 均经此模块输出，旧单进程 `services/mcp/server.py` 已移除

- **应用退出必须走 `stopAndWait()`**（并发等子进程死亡，整体 6s 上限）：异步 `stop()` 之后进程立即退出会把子进程过继给 launchd——它连 SIGTERM 都不响应，会继续占端口与 Qdrant 存储。

## MCP 进程 pipe buffer 阻塞事故（2026-07-25）

**现象**：MCP server.py 运行 4 天后 "失联"，端口 LISTEN 但 HTTP 请求全部超时。
**根因**：`_setup_logging()` 添加了 `StreamHandler(sys.stderr)`，但父进程（`PythonDaemon`，重构前为 MCPProcessManager 内联逻辑）在启动检测通过后停止读取 stderr pipe。几天后 pipe buffer 积满 64KB，任何 `logging.info()` 触发 `write()` 阻塞，uvicorn 主线程卡死，无法响应新连接。

**修复**：
- `agent-gateway` 仓的 `services/mcp/server.py` / `services/summarize/summarize.py`：移除 `StreamHandler()`，仅保留 `TimedRotatingFileHandler` 写文件日志
- `Sources/MCP/PythonDaemon.swift`：就绪信号检测通过后继续读取 pipe 并丢弃数据（双重保险）

**症状识别**：
- 进程旧（数天）、pipe stderr 有大量积压（`lsof -p PID` 看 SIZE/OFF 列）
- `sample PID` 显示主线程卡在 `write (libsystem_kernel.dylib)`
- 同一问题的 summarize.py 定时任务会永远不退出的挂起

**排查命令**：
```bash
lsof -p PID -a -d 2        # 看 stderr pipe 的积压字节数
sample PID 3 -file /dev/stdout | head -40  # 看调用栈
lsof -i :9001 -P           # 检查 MCP 端口
```
