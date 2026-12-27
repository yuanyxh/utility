# 命令行参考

Utility 的二进制同时提供 GUI 与命令行模式：带参数启动时进入命令行，不带参数启动时运行菜单栏应用。构建产物在 `.build/debug/utility` 或 `.build/release/utility`；打包安装后在 `/Applications/Utility.app/Contents/MacOS/utility`。下文统一用 `utility` 表示该二进制。

## 总览

```text
utility <子命令> [选项]
utility -a <agent 命令> [--dir <项目目录>]
```

| 子命令 | 用途 |
| --- | --- |
| `rss` | 抓取订阅、管理未读条目、生成日报 |
| `config` | 迁移配置、补齐默认键 |
| `graph` | 对账项目依赖图 |
| `render` | 离屏渲染网页并输出 HTML |
| `websearch` | 通过离屏浏览器执行 Google 搜索并输出 JSON |
| `workspace` | 工作区服务协议与 Mesh 消息 |
| `workspace-check` | 校验工作区模型读写与恢复计划 |
| `archive-check` | 导出、导入与校验用户数据归档 |
| `setup-check` | 检查依赖安装状态 |
| `settings-check` | 检查设置界面覆盖与保存往返 |
| `-a` / `--agent` | Agent 寄生模式：启动 Agent 并维护项目图 |

## Agent 模式

```bash
utility -a "claude -p 'analyze this module'"
utility --dir ~/projects/demo -a claude
```

- `-a` / `--agent`：要运行的 Agent 命令
- `--dir`：项目根目录，默认当前目录
- 启动后同步项目图、监听文件变更，并向 Agent 子进程导出 `MCP_PORT` 与 `MINO_BRAIN_MCP_PORT`
- 退出时停止 watcher 与索引器

## 配置：`config`

```bash
utility config --migrate --dry-run
utility config --migrate
```

| 选项 | 说明 |
| --- | --- |
| `--migrate` | 把默认模板新增的键合并进 `config.yaml`，并把浮点科学计数法改写为十进制 |
| `--dry-run` | 只打印变更，不写文件 |

输出 `added <键>` 与 `missing=<数量>`；写入时生成 `config.yaml.bak`。

## RSS：`rss`

```bash
utility rss --fetch
utility rss --unread
utility rss --mark-read <id>
utility rss --mark-all-read
utility rss --digest --fetch
utility rss --digest --date 2026-01-15
utility rss --dry-run
```

| 选项 | 说明 |
| --- | --- |
| `-f` / `--fetch` | 抓取全部订阅并入库新条目 |
| `-l` / `--unread` | 以 JSON 输出未读条目 |
| `-m` / `--mark-read <id>` | 标记指定条目已读 |
| `--mark-all-read` | 标记全部已读 |
| `--digest` | 生成并归档日报 |
| `--date <YYYY-MM-DD>` | 指定日报日期，默认当天 |
| `--dry-run` | 只做筛选预演，不抓正文、不写文件、不调用模型 |

同时传 `--digest` 与 `--fetch` 时，抓取作为日报流程的一部分执行。失败时退出码为 1 并在标准错误输出原因。

## 项目图：`graph`

```bash
utility graph --sync
utility graph --sync --root ~/projects/demo
```

| 选项 | 说明 |
| --- | --- |
| `--sync` | 把项目文件变更对账进 gateway 图库（必填） |
| `--root <目录>` | 项目根目录，默认当前目录 |

输出 `files=<文件数> symbols=<符号数> edges=<边数> elapsedMs=<耗时>`。

## 网页渲染：`render`

```bash
utility render --url "https://example.com/article"
utility render --url "https://example.com/article" --timeout 30 --max-chars 500000
```

| 选项 | 默认值 | 说明 |
| --- | --- | --- |
| `--url <地址>` | — | 要渲染的绝对 `http` / `https` 地址（必填） |
| `--timeout <秒>` | `20` | 渲染超时 |
| `--max-chars <字符数>` | `2000000` | 输出 HTML 字符上限 |

以单行 JSON 输出渲染结果，成功退出码 0，失败退出码 1。

## 联网搜索：`websearch`

```bash
utility websearch --query "swift concurrency"
utility websearch --query "swift concurrency" --limit 5 --timeout 30
```

| 选项 | 默认值 | 说明 |
| --- | --- | --- |
| `--query <关键词>` | — | 搜索关键词（必填） |
| `--limit <条数>` | `10` | 返回结果上限 |
| `--timeout <秒>` | `20` | 超时时间 |

输出一行 JSON；**MCP 客户端的 `websearch_engine` 工具不走该子命令**，而是由网关内置多引擎搜索实现。

## 工作区：`workspace`

管理 Agent Mesh 的工作区服务卡与消息：

```bash
utility workspace enable --workspace <id> --start-command 'claude --continue'
utility workspace disable --workspace <id>
utility workspace status
utility workspace list --json
utility workspace send --to <服务 id> --kind task --text '检查测试'
utility workspace inbox --service <服务 id> --limit 20
```

| 子命令 | 选项 | 说明 |
| --- | --- | --- |
| `enable` | `--workspace <id>`、`--start-command <cmd>` | 注册工作区服务卡并监听收件箱 |
| `disable` | `--workspace <id>` | 停止注册与监听 |
| `status` | `--json` | 查看本机服务状态 |
| `list` | `--json` | 列出全部服务（含 peer） |
| `send` | `--to <id>`、`--kind <notify\|task\|reply>`、`--text <正文>`、`--sender <id>`、`--reply-to <消息 id>` | 发送消息 |
| `inbox` | `--service <id>`、`--limit <条数>` | 读取收件箱 |

协议语义见[工作区协作指南](guides/agent-mesh.md)。

## 工作区模型检查：`workspace-check`

```bash
utility workspace-check --state ~/.config/utility/workspaces.json
utility workspace-check --roundtrip ~/.config/utility/workspaces.json
utility workspace-check --restore ~/.config/utility/workspaces.json --live s1,s2
```

| 选项 | 说明 |
| --- | --- |
| `--state <文件>` | 打印工作区与会话数量 |
| `--roundtrip <文件>` | 读取并重写，校验 JSON 往返一致 |
| `--restore <文件>` | 打印可恢复会话与需重建的主终端 |
| `--live <ids>` | 与 `--restore` 配合，逗号分隔的存活 tmux 会话 id |

## 数据归档：`archive-check`

```bash
utility archive-check --scopes
utility archive-check --export ~/Desktop/utility-backup.zip
utility archive-check --export backup.zip --scope config,memory --secrets
utility archive-check --import backup.zip --dry-run
utility archive-check --import backup.zip --remap notes=/path/to/notes --policy overwrite
utility archive-check --roundtrip
```

| 选项 | 说明 |
| --- | --- |
| `--root <目录>` | 配置目录，默认 `~/.config/utility` |
| `--scopes` | 列出可选导出范围与默认勾选 |
| `--export <ZIP>` | 导出到指定 ZIP |
| `--scope <列表>` | 逗号分隔的范围：`config`、`memory`、`local`、`terminal`、`notes`、`usage` |
| `--secrets` | 导出时保留 API 密钥 |
| `--import <ZIP>` | 从指定 ZIP 导入 |
| `--dry-run` | 只校验导入，不写入 |
| `--remap <角色=路径>` | 外部目录重映射，如 `notes=/path`；可重复 |
| `--qdrant-destination <目录>` | 恢复 Qdrant 数据目录 |
| `--policy <skip\|overwrite>` | 同名文件策略，默认 `skip` |
| `--roundtrip` | 在临时目录内完成导出与导入往返 |

## 依赖检查：`setup-check`

```bash
utility setup-check
utility setup-check --root ~/.config/utility
```

逐项输出 `xcode`、`homebrew`、`python`、`tmux`、`gateway`、`embedder`、`reranker` 的状态，用于无界面确认运行环境。

## 设置检查：`settings-check`

```bash
utility settings-check --coverage
utility settings-check --coverage --roundtrip --render /tmp/settings-render
```

| 选项 | 说明 |
| --- | --- |
| `--coverage` | 检查默认配置全部叶子键是否被设置界面覆盖 |
| `--roundtrip` | 在当前配置目录验证校验、保存、备份与重载；要求当前 HOME 与系统账户 HOME 不同 |
| `--render <目录>` | 离屏渲染各设置分类截图到指定目录 |

`--coverage` 与 `--roundtrip` 通常用于隔离验证，配合 `scripts/e2e-settings.sh` 在临时 HOME 中运行。
