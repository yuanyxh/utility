# 文件、目录与环境变量

本文列出 Utility 运行时会用到的配置、数据、缓存与日志位置，便于备份、排障与清理。

## 配置与数据

根目录：`~/.config/utility/`

| 路径 | 内容 |
| --- | --- |
| `config.yaml` | 宿主用户配置，首次启动生成 |
| `agent-gateway.yaml` | 由宿主生成或维护的网关原生配置 |
| `classifier/` | 可选的安全分类器通用规则目录（`commands/`、`shapes/`、`policy/`、`providers.yaml`、`rewrite.yaml`），详见[安全分类器规则](../guides/local-classifier.md) |
| `mcp-venv/` | 首次启动安装的 `agent-gateway` wheel 与 Python 依赖 |
| `notes/` | 笔记目录：`MCP/Skills/`、`MCP/System_Prompts.md`、`wiki/`（每日总结产出与 `Rules/` 规则源）等；`Extracts/` 与 `MCP/Rules/` 已停用 |
| `data/qdrant/` | 本地 Qdrant 向量库（热层与冷层），可由 `mcp.qdrantPath` 覆盖 |
| `data.sqlite` | 剪贴板、RSS、任务状态等宿主数据 |
| `memory_graph.sqlite` | 记忆图、事实、锚点、神经网突触 |
| `token_usage.sqlite` | 模型代理用量记录 |
| `tool_output.sqlite` | 模型代理记录的工具输出日志 |
| `workspaces.json` | 工作区列表、布局与协议配置 |
| `projects.json` | 项目登记表（工作区自动登记，供图查询白名单） |
| `terminal-sessions.json` | 终端会话元数据 |
| `retrieval_thresholds.json` | 自动标定的检索分数地板 |
| `prompts/` | 用户提示词覆盖文件 `<feature>.md` |
| `runtime/*.json` | 运行中服务状态（`gateway-edge.json`、`proxy.json`、`memory-worker.json`、`scheduler-worker.json`） |
| `run/` | worker 的 Unix socket 与运行锁 |
| `mesh/` | 服务卡与收件箱数据（默认位置） |
| `trace/` | 检索与调试追踪输出 |

备份或迁移请使用[数据迁移](../guides/migration.md)中的导出功能，不要直接打包 `mcp-venv/` 与运行中的 socket。旧 `Extracts/` 存量迁移会在笔记目录内创建 `.bak-extracts-migration-<时间戳>-<随机后缀>` 备份并保留源文件，人工确认校验报告后再移入废纸篓；回退需先停服，从该备份恢复 `Extracts/`、把 `wiki/` 与 `_ports/` 移入废纸篓，并回退到当前已部署基线（不得丢弃代理互操作修复），详见[AI 记忆](../guides/ai-memory.md#笔记目录)。

## 项目图

| 路径 | 内容 |
| --- | --- |
| `<配置目录>/projects/<sha256(realpath(项目根目录))[:16]>/graph.sqlite` | 项目依赖图 |
| 同目录 `graph.log` | 网关索引日志（JSON Lines） |
| 同目录 `refresh.lock` | 后台刷新锁 |
| `~/Library/Logs/Utility/graph.log` | 宿主侧图事件日志 |

## 缓存与模型

| 路径 | 内容 | 覆盖方式 |
| --- | --- | --- |
| `~/.cache/utility/fastembed/` | 嵌入模型缓存 | `mcp.fastembedCacheDir` |
| `~/.cache/utility/models/reranker/` | 交叉编码器重排模型 | 环境变量 `RERANK_MODEL_DIR` |
| `~/.cache/utility/clip/` | 剪贴板图片缓存 | — |
| `~/.cache/utility/stage/` | Stage 暂存文件缓存 | — |
| `~/.cache/utility/packaging/` | 打包脚本自动克隆的 gateway 仓库缓存 | 环境变量 `GATEWAY_CACHE` |

模型缓存删除后会按需重新下载。

## 日志

日志位于 `~/.cache/utility/`，按大小轮转（`general.logMaxSize`、`general.logBackupCount`）：

| 文件 | 来源 |
| --- | --- |
| `debug.log` | 宿主运行日志、Swift 侧 `[llm]` 结构化日志 |
| `rss_daily.log` | RSS 抓取与日报日志 |
| `server-gateway-edge-local.log` | 网关入口进程 |
| `server-memory-worker-local.log` | 记忆 worker |
| `server-scheduler-worker-local.log` | 调度 worker |
| `server-token-proxy-local.log` | 模型代理服务进程 |
| `token_proxy-token-proxy-local.log` | 模型代理请求与路由日志 |
| `llm_client-gateway-edge-local.log`、`llm_client-memory-worker-local.log` | Python 侧 LLM 调用结构化日志 |
| `summarize.log` | 每日记忆总结任务 |
| `quality-gateway-edge-local.log` | 内容质量评分 |

多角色日志命名为 `<logger>-<role>-<tenant>.log`，本地租户后缀为 `local`。常用查看方式：

```bash
tail -f ~/.cache/utility/debug.log
tail -f ~/.cache/utility/rss_daily.log
tail -f ~/.cache/utility/server-gateway-edge-local.log
tail -f ~/.cache/utility/token_proxy-token-proxy-local.log
```

## 环境变量

| 变量 | 作用 |
| --- | --- |
| `UTILITY_GATEWAY_USE_WHEEL=1` | 开发态不注入同级仓 `PYTHONPATH`，改用 `~/.config/utility/mcp-venv` 中的 wheel |
| `UTILITY_GATEWAY_URL` | 供 `utility workspace` 子命令覆盖网关地址（联合调试用） |
| `RERANK_MODEL_DIR` | 覆盖重排模型目录 |
| `RECALL_RERANK=0` | 关闭 recall 的交叉编码器重排 |
| `SIGNING_IDENTITY` | 打包脚本使用的代码签名身份 |
| `GATEWAY_REPO` | 打包时指定 `agent-gateway` 仓库路径 |
| `GATEWAY_REF`、`GATEWAY_REMOTE` | 打包时自动克隆 gateway 的引用与远端地址 |
| `GATEWAY_CACHE` | 打包缓存目录 |
| `RENDER=0` | `scripts/e2e-settings.sh` 跳过离屏渲染 |
| `KEEP_TEMP=1` | 隔离验证脚本保留临时目录供排查 |
| `PYTHON` | 隔离验证脚本使用的 Python 解释器 |

宿主向 Python 子进程注入的环境变量（如 `GATEWAY_HOME`、`GATEWAY_CACHE`、`GATEWAY_LANG`、`GATEWAY_TENANT_ID`、`MCP_PORT`、`MODEL_PROXY_PORT`）由程序自动管理，不需要在 shell 中配置；跨语言环境变量清单由跨仓契约固定。
