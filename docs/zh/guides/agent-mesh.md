# 工作区协作（Agent Mesh）

Agent Mesh 让不同工作区中的 Agent（本机或同一网关下的其他机器）通过服务卡与消息互相协作：发送任务、回执结果、查看状态，以及在需要时拉起目标工作区的 Agent 会话。

## 组成

- 每个工作区对应一张服务卡（`kind=workspace`），包含 id、名称、状态、启动命令与心跳
- 消息保存在目标服务的收件箱中，类型包括 `notify`、`task`、`reply` 与 `control`
- 服务卡注册、心跳、消息投递与跨机转发由 `agent-gateway` 的 `/mesh/*` 接口完成；Utility 负责工作区协议、收件箱监听与会话注入
- 门控条件：`mcp.enabled: true` 且 gateway 可用；关闭 MCP 时整条链路静默

## 启用工作区协议

```bash
utility workspace enable --workspace <工作区 id> --start-command '/opt/homebrew/bin/claude --continue'
utility workspace disable --workspace <工作区 id>
```

- `--start-command` 可省略：此时按工作区 `protocol.startCommand` → 全局 `workspace.agentCli` 的顺序解析；都为空时工作区保持 `offline` 且不可被远程拉起
- 本地点击工作区始终打开普通 shell；启动命令只在 `service_start` 新建会话时执行
- 工作区 id 可在 `~/.config/utility/workspaces.json` 中查看，或使用 `utility workspace list --json`

## 状态判定

| 状态 | 含义 |
| --- | --- |
| `ready` | 主 tmux 会话前台进程名等于启动命令的第一个 token（例如 `claude`） |
| `offline` | 心跳过期，或主会话只是普通 shell，或未配置启动命令 |
| `starting` | 已收到启动请求，等待 Agent 就绪 |
| `busy` / `blocked` | 只能由 Agent 主动上报 |

Utility 每 30 秒刷新心跳，并按上述判据派生 `ready` / `offline` 状态。

## 发送与查看消息

```bash
utility workspace status
utility workspace list --json
utility workspace send --to <服务 id> --kind task --text '请检查 tests 目录的新失败用例'
utility workspace inbox --service <服务 id> --limit 20
```

| 消息类型 | 行为 |
| --- | --- |
| `notify` | 在目标侧弹系统通知 |
| `task` | 以单行提示词注入目标主会话，并附带完成后用 `service_send(kind=reply)` 回执的指令 |
| `reply` | 注入目标主会话，不附带回执指令（避免回执乒乓） |
| `control` | 仅用于启动请求（由 `service_start` 写入） |

消息投递不保证送达也不重试；失败会立即返回错误码（如 `target_offline`），由调用方决定是否重发或先 `service_start`。

## 远程拉起

- `utility workspace send` 与 MCP 的 `service_start` 都可以向目标写入启动请求
- 收到启动请求时，若主会话前台是普通 shell，会用 tmux 注入启动命令；没有可用会话时新建主会话
- 目标 Agent 未就绪时，`task` / `reply` 消息会先排队（上限 10 条），Agent 就绪后按顺序投递，15 秒内未投递则丢弃
- 向 Agent TUI 注入文本分两步：先发文本，再发送两次回车，避免 TUI 把换行当成粘贴内容

## MCP 工具

Agent 可以直接调用以下工具：

| 工具 | 用途 |
| --- | --- |
| `service_list` | 列出本机与 peer 的服务卡 |
| `service_register` / `service_deregister` | 注册或移除服务卡（仅本机来源） |
| `service_heartbeat` | 续心跳，可上报 `busy` / `blocked` |
| `service_probe` | 探测服务是否存活 |
| `service_send` | 发送消息，可带 `reply_to` |
| `service_inbox` | 读取收件箱 |
| `service_start` | 请求可启动的服务拉起 Agent |

Agent 收到 `MESH TASK` 提示词时，完成后按提示调用 `service_send(kind="reply", reply_to=<消息 id>)` 回复。

## 网关配置

Mesh 的网关侧配置位于 `agent-gateway.yaml` 的 `server.mesh.*`（由宿主写入或用户维护）：

| 配置键 | 说明 |
| --- | --- |
| `server.mesh.enabled` | 启用 Mesh |
| `server.mesh.gatewayId` | 网关标识，跨机转发时 peer 的 `name` 必须与其一致 |
| `server.mesh.dataDir` | 服务卡与收件箱目录，空串使用网关默认目录 |
| `server.mesh.token` | 跨机访问令牌；`bind` 非回环地址时必填 |
| `server.mesh.advertiseUrl` | 对外公布的地址 |
| `server.mesh.heartbeatTtlSeconds` | 心跳过期时间，默认 120 秒 |
| `server.mesh.peers` | 其他网关列表，每项包含 `name`、`baseUrl`、`token` |

跨机使用要求把 `server.mcp.bind` 改为可访问地址并设置 `server.mesh.token`；非本机来源的 `/mesh/*`、REST 与 MCP 请求都需要 Bearer token。

## 典型流程

1. 在工作区 A 的主会话中让 Agent 调用 `service_send(sender="A", recipient="<B 的服务 id>", kind="task", payload="...")`
2. 若工作区 B 尚未启动 Agent，先调用 `service_start`；Utility 拉起 `claude --continue`
3. 消息在 B 就绪后注入其主会话
4. B 完成后通过 `service_send(kind="reply", reply_to=<task 消息 id>)` 发送结果，结果进入 A 的收件箱并注入 A 的会话

## 注意事项

- 服务卡与收件箱使用文件目录存储；过期卡只标记 `offline` 不删除，移除只走 `deregister`（移入 `.trash`）
- 收件箱文件由消费方处理；应用启动前已存在的旧文件不会重复通知
- 本地多个 Utility 实例或 CLI 同时写 `workspaces.json` 时，通过文件锁与协议字段合并避免互相覆盖
- 完整协议字段与 HTTP 接口见仓库架构文档 `.claude/docs/architecture/agent-mesh.md`
