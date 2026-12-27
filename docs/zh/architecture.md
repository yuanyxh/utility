# 架构

Utility 由 Swift 宿主应用与独立 Python 能力层 `agent-gateway` 组成。宿主负责桌面体验、系统集成、本地存储与进程编排；能力层负责模型调用、MCP 服务、记忆与检索、项目图、网页读取与代理转发。

```mermaid
flowchart TD
    App["Utility.app（Swift / AppKit）"] --> Proxy["模型代理（proxy）"]
    App --> Edge["网关入口（gateway-edge）"]
    App --> Workers["memory-worker / scheduler-worker"]
    App --> Graph["项目图索引器"]
    App --> Proxy
    Agent["Agent 客户端"] --> Proxy
    Agent --> Edge
    Edge --> Workers
    Workers --> Memory["Qdrant + memory_graph.sqlite"]
    Workers --> Notes["笔记目录"]
    Graph --> ProjectGraph["graph.sqlite"]
```

## 宿主应用

### 分层

| 目录 | 职责 |
| --- | --- |
| `Sources/Core/` | 共享契约与基础设施（Foundation、GRDB、Yams、CryptoKit、SystemConfiguration），禁止导入 UI 框架（`scripts/check-architecture.py` 校验） |
| `Sources/Platform/` | 无视图的平台适配与 UI 契约：粘贴、选中文本、热键、剪贴板类型、面板协议、窗口定位 |
| `Sources/App/` | 应用装配与界面：入口、菜单栏、设置窗口、首启向导、导出向导 |
| 领域目录 | `Workspace/`、`Terminal/`、`Clipboard/`、`Translation/`、`Stage/`、`Task/`、`RSS/`、`MCP/`、`Scanner/`、`Render/` 等各自持有领域逻辑与视图 |

### 核心机制

- **EventBus**：类型化事件总线（`EventKey<Payload>`），跨模块通信不得直接持有对方引用
- **面板栈**：剪贴板、翻译等浮动面板经 EventBus 请求显示/关闭，由 `PanelManager` 统一管理；Stage 不进入面板栈
- **配置**：`ConfigManager` 加载并热重载 `config.yaml`；设置窗口覆盖全部配置键，保存时重写 YAML 并重新生成 `agent-gateway.yaml`
- **存储**：GRDB（SQLite）保存剪贴板、RSS、任务状态与用量；`workspaces.json` 使用文件锁串行读写
- **终端**：SwiftTerm 渲染，tmux 私有 socket 承载会话
- **热键**：Carbon 全局热键，启动时注册
- **i18n**：`Sources/Resources/<lang>.json` 为唯一来源，生成的 `L10nKeys.swift` 提供类型化访问

## AI 能力层

Python 代码全部在 `agent-gateway` 仓，通过内置 wheel 分发，首次启动安装到 `~/.config/utility/mcp-venv`。宿主按模块名启动以下角色：

| 角色 | 职责 |
| --- | --- |
| `memory-worker` | 记忆写入、检索、锚点、快照与归档；通过 Unix socket 提供 IPC |
| `scheduler-worker` | 租约调度与定时任务状态 |
| `gateway-edge` | 对外提供 MCP（Streamable HTTP，`/mcp`）、REST `/api/*` 与 Mesh `/mesh/*`；无状态能力直接处理，记忆类请求转发给 worker |
| `proxy` | 模型代理：路由、协议转换、内容治理与用量记录 |
| `graph-indexer` | 项目符号与调用图索引 |
| `summarize` | 每日记忆总结（由定时任务调用） |

`GatewayProcessSupervisor` 按 `memory-worker → scheduler-worker → gateway-edge` 顺序启动，各角色独立崩溃重启；应用退出时并发等待所有角色退出。`PythonDaemon` 负责健康探测、重启与日志，端口探测结果缓存，显式配置的端口优先。

### 开发态与打包态

- 开发态若存在同级 `../agent-gateway`，使用其 `src/agent_gateway` 源码与提示词
- 打包态使用随应用分发的 wheel 与 `Sources/Gateway/prompts/` 副本
- `UTILITY_GATEWAY_USE_WHEEL=1` 强制使用已安装 wheel，用于本地验证打包路径

## 跨仓契约

完整契约清单、生成物与同步流程见[跨仓契约](contracts.md)。协议与数据结构由 `agent-gateway` 仓导出，宿主只消费与校验：

| 内容 | 说明 |
| --- | --- |
| 契约文件 | `Sources/Gateway/` 下的 17 个 JSON 契约，逐字节同步自 gateway 仓 |
| Swift 常量 | 由 `scripts/gen-contracts.py` 的 8 个生成器产出，禁止手改生成文件 |
| 校验 | `scripts/check-contracts.py` 校验全部契约消费者；`scripts/gen-contracts.py --check` 校验生成结果 |
| 提示词 | `contracts/prompts.json` 声明 28 个提示词与 7 个分组；设置页按契约展示与校验 |
| 数据文件 | `contracts/data.json` 声明持久化文件清单，`ArchiveScope` 与其双向一致 |
| 可观测性 | `contracts/observability.json` 冻结 8 个日志渠道的事件、字段与隐私约束 |

契约变更流程：先在 `agent-gateway` 更新并导出，再同步到 `Sources/Gateway/`，运行生成器与校验脚本，最后同步本文档与配置。

## 数据流示例

### 一次 `recall`

1. Agent 客户端通过 `http://127.0.0.1:<端口>/mcp` 调用 `recall`
2. `gateway-edge` 解析租户与请求，经 IPC 转发给 `memory-worker`
3. worker 并行检索热层、冷层与笔记，进行分数地板判定、交叉编码器重排与词面救援
4. 注入记忆锚点画像与关联项，返回结果、候选与 trace 信息

### 一次模型请求

1. 客户端把请求发往 `http://127.0.0.1:<端口>/open/v1/...`
2. `proxy` 识别协议与请求 profile，必要时做规则注入、工具输出去重、输出瘦身
3. 按 `body.model` 选择提供方并映射路径，必要时转换协议后转发上游
4. 记录 usage 与工具输出，按需追加响应注记并返回客户端

## 进一步阅读

- 面向人的各功能说明见[功能指南](README.md#功能指南)
- 开发与验证流程见[开发指南](development.md)
- 模块级实现细节与不变量在仓库的 `.claude/docs/architecture/` 目录，面向维护代码的 Agent
