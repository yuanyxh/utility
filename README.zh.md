# Utility

[English](README.md) | 简体中文

macOS 菜单栏工具，内置本地 AI Agent 能力层：剪贴板历史、翻译、OCR 取词、拖拽暂存、RSS 日报、定时任务、网速监控、终端工作区，以及由 [agent-gateway](https://github.com/demo-user/agent-gateway) 提供模型的本地 AI 能力。

应用本身使用 Swift + AppKit 编写；所有模型调用、MCP 记忆服务、项目图索引与 HTTP 代理都由 Python 包 `agent-gateway` 提供，由应用以子进程方式启动。

## 安装

环境要求：macOS 14+、Swift 5.9+（Xcode Command Line Tools）。AI 能力还需要 Python 3.12+；终端工作区需要 tmux（`brew install tmux`）。

从源码构建：

```bash
git clone https://github.com/demo-user/utility.git
cd utility
swift build -c release
.build/release/utility &
```

直接 `swift build` 时，Python 层来自同级仓库 `../agent-gateway/src/agent_gateway`。打包版会随包分发 gateway wheel，首次启动时装进 `~/.config/utility/mcp-venv`。本地不打包也可以验证 wheel 路径：

```bash
UTILITY_GATEWAY_USE_WHEEL=1 .build/debug/utility
```

正式发布使用 `scripts/package-utility.sh` 打包，见[打包](#打包)。

## 快速上手

| 热键 | 动作 |
| --- | --- |
| `cmd+shift+c` | 打开剪贴板历史 |
| `option+d` | 翻译选中文本 |
| `option+s` | 截取屏幕区域并 OCR 翻译 |
| `option+space` | 显示或隐藏终端工作区 |
| 拖到屏幕左下角 | 暂存文件、文本选区或 URL |

默认以 regular 应用形态运行（Dock 图标、主菜单，终端窗口为主窗口）。将 `app.hideDockIcon` 设为 `true` 后，终端窗口关闭时切换为纯菜单栏形态。

> **默认会消耗 token 的功能**：`mcp.summaryEnabled: true` 每天在 `mcp.summaryHour`（默认 17:00）运行记忆总结，调用 `ai` 配置的模型；不需要时可在 `~/.config/utility/config.yaml` 关闭。模型代理与翻译也会调用 `ai` / `modelProxy.providers` 配置的模型。

## 功能

### 剪贴板历史

记录复制的文本、文件、图片与 HTML。`cmd+shift+c` 打开面板，`↑` / `↓` 移动选中项，`Enter` 粘贴回原应用并关闭，`Esc` 关闭。

| 配置项 | 默认值 | 说明 |
| --- | --- | --- |
| `clipboard.maxDays` | `3` | 超过这么多天的条目会被清理 |
| `clipboard.excludeApps` | `SecurityAgent`、`KeychainAccess` | 不从这些应用记录 |
| `clipboard.hotkey` | `cmd+shift+c` | 打开面板的热键 |
| `clipboard.pollInterval` | `0.3` | 剪贴板轮询间隔（秒） |

### 翻译与 OCR 取词

翻译需要配置 `ai.apiKey`；OCR 取词还需要授予「屏幕录制」权限。

| 动作 | 效果 |
| --- | --- |
| `option+d` | 将选中文本翻译为目标语言 |
| `cmd+Enter` | 翻译面板中输入的内容 |
| `Enter` / `Shift+Enter` / `Esc` | 粘贴并关闭 / 换行 / 关闭 |
| `option+s` | 暗化屏幕并框选区域，松开后识别并翻译 |

`translation.targetLang` 设为 `auto` 时，模型在 `translation.firstLang` 与 `translation.secondLang` 之间自行判断方向。翻译提示词与其他提示词统一在 设置 → 提示词模板 中编辑。

### 拖拽暂存

把文件、文本选区或 URL 拖到左下角暂存窗口，再拖出到任意应用。`stage.moveOnDragOut` 控制拖出文件时是否允许移动原文件；成功拖出后条目会从列表中移除。

### RSS 与日报

| 命令 | 作用 |
| --- | --- |
| `utility rss --fetch` | 抓取所有订阅源的新条目 |
| `utility rss --unread` | 以 JSON 列出未读条目 |
| `utility rss --mark-read <id>` | 标记单条已读 |
| `utility rss --mark-all-read` | 全部标记已读 |
| `utility rss --digest [--fetch]` | 立即生成日报 |
| `utility rss --dry-run` | 只做筛选，不写文件 |
| `utility render --url <url>` | 用离屏 WKWebView 渲染页面并输出 HTML |

`rss.daily.enabled: true` 时注册内部任务 `rss-daily`。一次运行依次完成：抓取订阅源、按归一化 URL 去重、抓取正文并按预算降级（本地抓取 → 代理 → 离屏渲染）、通过 gateway 质量评分器评分、把索引页（`kind=digest`）拆成外链文章、为保留条目生成摘要，最后写入 `<outputDir>/YYYY/<quarter>/YYYY-MM-DD.md`。日报分三部分：保留文章（标题、保留理由、Markdown 围栏包裹的正文预览）、按原因分组的已过滤条目、失败条目。

`rss.daily.filterTypes` 是传给评分器的自定义过滤文本；评分结果 `types` 命中且给出正文逐字引文时过滤该条目。类别 `media`、`document`、`other` 一律过滤。条目只按 URL 去重，已归档链接不会再出现。预览与标题已是目标语言时保持原文不翻译，译文语言不符目标语言时回退原文。

常用配置（完整列表见 `default-config.yaml` 与设置窗口）：

| 配置项 | 默认值 | 说明 |
| --- | --- | --- |
| `rss.daily.enabled` | `false` | 注册每日日报任务 |
| `rss.daily.cron` | `0 10 * * *` | 5 段 cron；留空表示仅手动触发 |
| `rss.daily.outputDir` | `""` | 输出根目录；为空时用 `<笔记目录>/RSS` |
| `rss.daily.filterTypes` | `[]` | 自定义过滤文本，与评分器 `types` 匹配 |
| `rss.daily.quality.profile` | `default` | `agent-gateway.yaml` 中 `quality.profiles` 的画像名 |
| `rss.daily.quality.threshold` | `60` | 保留条目的最低分（0–100） |
| `rss.daily.quality.onError` | `keep` | 评分缺失或失败时的策略：`keep` 或 `filter` |

### 定时任务

任务按 5 段 cron 触发，也可在菜单栏手动点击运行。`mode: manual` 只在菜单点击时运行，再次点击会结束进程；`mode: cron` 按计划运行，睡眠后唤醒会补触发。

```yaml
tasks:
  - name: daily report
    trigger: '0 10 * * *'
    exec: { type: sh, command: ~/scripts/daily-report.sh }
    enabled: true
    mode: cron
```

`exec.type` 支持 `sh`、`js`、`shortcuts`、`py`，也可直接写 `shortcuts://` 字符串。

### 网速监控

菜单栏显示物理网卡的上传/下载速率（离线时为 `0.00B`）。按住 `Cmd` 拖动可调整位置。

### 终端工作区

工作区窗口由工作区列表、主终端与子终端区组成。会话通过私有 socket 交由 tmux 管理，退出应用后继续运行，下次打开自动重新附着。

| 动作 | 效果 |
| --- | --- |
| 左侧工作区列表 | 切换、新建、重命名或移除工作区 |
| 子终端面板的 `+` | 新建子终端 |
| 行上的 `×` | 关闭会话并结束其进程 |
| `⌘←` / `⌘→`（加 `⇧`） | 跳到行首/行尾（并扩展选区） |
| 拖动 / 滚轮 | 选择文本；启用鼠标模式的 TUI 仍能收到滚轮 |
| 点击通知 | 打开发出 OSC 9 / 777 的会话 |

子终端底部状态栏显示当前 git 分支。`terminal.alwaysOnTop: true` 让窗口始终位于其他窗口之上；热键与置顶修改需要重启生效。

### 菜单栏

状态栏菜单提供：设置、开机自启、RSS（抓取 / 全部已读）、MCP 服务状态（运行中 / 重启 / 数据路径）、任务列表、清空剪贴板与退出。MCP 与模型代理各自提供重启入口。

## AI Agent 层

宿主从受管 venv 中按模块名启动 `agent-gateway` 的 Python 层。服务内部实现见 `agent-gateway` 仓库；本仓库负责宿主接线、提示词可视化设置与打包。

```mermaid
flowchart TD
    App["Utility.app（Swift / AppKit）"] --> Proxy["模型代理"]
    App --> MCP["MCP 记忆服务"]
    App --> Graph["项目图索引器"]
    Agent["Agent CLI"] --> Proxy
    Agent --> MCP
    MCP --> Memory["热/冷记忆 + 记忆图"]
    MCP --> Project["graph.sqlite"]
```

### 模型代理

Token 代理转发 Anthropic 与 OpenAI 协议流量，提供模型路由、协议转换、用量记录与 token 治理。

```yaml
modelProxy:
  enabled: true
  providers:
    - name: example
      url: "https://api.example.com/anthropic"
      apiFormat: anthropic
      apiKey: "xxxx"
      models: [your-model]
```

将 Agent 的 base URL 指向 `http://localhost:<端口>/open/v1`（`/v1` 为协议原生入口）。`/raw/v1` 是透明入口：保留提供方路由，但跳过规则注入、工具输出去重、输出裁剪与响应注记。

路由按 `body.model` 精确匹配提供方的 `models`；命中则路由到该提供方并保留原模型名，否则回退到 `providers[0]` 并使用 `models[0]`。`apiFormat` 支持 `anthropic` 或 `openai`，客户端协议不同时双向转换。`apiKey` 为空时透传客户端密钥。

| 配置项 | 默认值 | 说明 |
| --- | --- | --- |
| `modelProxy.enabled` / `port` | `false` / `0` | 启动代理；`0` 自动选择空闲端口 |
| `modelProxy.toolOutputDedup` | `true` | 把字节完全相同的工具结果折叠成短提示 |
| `modelProxy.outputFilter.enabled` | `true` | 裁剪过长 shell 输出并无损压缩 JSON |
| `modelProxy.outputFilter.maxBytes` | `0` | 只有超过该大小的输出才裁剪（`0` = 网关默认，低于旧宿主默认） |
| `modelProxy.responseAnnotationEnabled` | `true` | 在最终回复末尾追加本轮改写摘要行 |
| `modelProxy.contextWarnTokens` | `0` | 超过该上下文大小时提示新开会话（`0` 关闭） |
| `modelProxy.classifierModel` | `""` | 安全分类器请求使用的模型；启用代理时设置界面要求必填（留空保持请求原模型） |
| `modelProxy.clientAccel` | `enabled: true` | 安全分类器请求 profile 的客户端白名单 |
| `modelProxy.clientText` | `replaceDefaults: false` | 客户端注入的续写/摘要前缀与标签 |
| `modelProxy.maxRestarts` / `restartDelayMs` | `3` / `2000` | 进程重启策略 |

白名单客户端的安全分类器请求（非流式、无 tools、≤2 条消息）会跳过全部内容改写（规则注入、工具输出去重/压缩、注记剥离、响应注记）并改路由到 `modelProxy.classifierModel`，保证严格的裁决文本不被污染；同时把小于 256 的 `max_tokens` 提升到 256，并在响应侧把含唯一明确 `<severity>N</severity>` 的输出归一化为严格裁决文本（不可修复时原样透传）。启用代理时必须配置该模型（设置界面强制校验，留空时代理拒绝启动）。

### MCP 记忆服务

记忆服务通过 Streamable HTTP 在 `http://127.0.0.1:<端口>` 暴露 MCP 工具。接入 MCP 客户端：

```bash
claude mcp add --transport http demo-mcp http://127.0.0.1:<端口>
```

记忆分三层：

| 层 | 存储 | 内容 | 生命周期 |
| --- | --- | --- | --- |
| hot | mem0 + 本地 Qdrant | 原始记忆事实 | 由 gateway 归档/分级策略管理 |
| cold | Qdrant 集合 `knowledge_base` | 聚合摘要 | 长期保留 |
| notes | 笔记目录下的 Markdown / 文本 | 沉淀文档 | 永久 |

归档 pass 会把热层归档点物理迁出到同存储的 `<hot>_archive` Qdrant 集合；`GET/POST /api/memories/archive` 查询状态并接受 `run`/`rollback`，`memory_get` 与生命周期操作跨热层/归档层读取与搬移。

记忆图（`memory_graph.sqlite`）保存版本链、episode 归属、提及、事实边、记忆锚点以及由加权突触组成的联想网络；`recall` 合并密集热/冷检索、全量词面记忆臂与笔记关键词兜底。记忆锚点把有长期证据的实体晋升为锚点，并在 `recall` 与 `anchor_get` 中注入受限的事实画像。

工具列表：

| 工具 | 作用 |
| --- | --- |
| `remember` / `remember_batch` | 写入记忆（事实、上下文、维度、重要性、关联） |
| `recall` | 分层检索，返回锚点、关联项与候选 |
| `memory_get` / `memory_expand` | 读取单条记忆正文；沿关联扩展 |
| `memory_graph` | 沿版本、episode、来源、矛盾、事实或突触边查询 |
| `anchor_get` / `anchor_list` | 读取单个锚点画像 / 列出活跃锚点 |
| `catch_up` | 分页拉取近期记忆 |
| `forget` / `set_memory_processed` | 作废记忆 / 更新处理位 |
| `project_lookup` / `project_impact` | 代码符号查找与多跳影响分析 |
| `websearch_engine` / `read_url` | 多引擎搜索与网页转 Markdown |
| `tool_resource` | 读取 skill 的附属资源 |
| `service_*`（8 个工具） | Agent Mesh 服务卡、消息、收件箱与启动 |

`<笔记目录>/MCP/Skills/` 下的每个 `.md`（或包含 `SKILL.md` 的目录）也会注册为工具。目录型 skill 可带 `references/`、`agents/`、`scripts/`，经 `tool_resource` 读取。

笔记目录布局（`mcp.knowledgeBasePath`，默认 `~/.config/utility/notes/`）：

| 路径 | 含义 |
| --- | --- |
| `MCP/Skills/` | 动态 MCP 工具 |
| `Rules/` | 每日总结提炼出的规则 |
| `MCP/System_Prompts.md` | 代理注入每轮用户消息的规则文本 |
| `Extracts/` | 每日总结的中间产物 |
| 其他 `.md` | 沉淀的知识文章 |

`examples/` 提供中英文 `System_Prompts.md` 模板（`en/`、`zh-Hans/`），可复制到笔记目录作为起点。

常用配置（完整列表与默认值见 `Sources/Resources/default-config.yaml` 与设置窗口）：

| 配置项 | 默认值 | 说明 |
| --- | --- | --- |
| `mcp.enabled` / `port` | `true` / `0` | 启动服务；`0` 自动选择空闲端口 |
| `mcp.knowledgeBasePath` / `qdrantPath` | `""` | 笔记目录与向量库；为空用默认路径 |
| `mcp.embedderModel` / `embedderIdleUnloadSeconds` | `""` / `600` | 嵌入模型；空闲卸载 |
| `mcp.summaryEnabled` / `summaryHour` | `true` / `17` | 每日总结计划 |
| `mcp.synonyms` | `{}` | 用户自定义检索同义词扩展 |
| `mcp.toolDefaults` | `{}` | 空表，内置默认由 gateway 提供 |
| `mcp.neuron.*` / `mcp.brain.*` | 见模板 | 联想网络与记忆脑开关 |
| `search.runtime.timeoutSeconds` / `parallel` | `25` / `false` | 网页搜索级联限制 |

修改 `mcp.*` 后需从菜单栏重启 MCP 服务。

### 每日记忆总结

记忆总结与 RSS 日报是两个独立的内部任务。记忆总结（`mcp.summaryEnabled`）在 `mcp.summaryHour` 运行：聚类近期记忆，提炼为笔记目录下的 Markdown 文章，抽取持久规则写入 `Rules/`，然后提交笔记目录。日志在 `~/.cache/utility/summarize.log`。

### 提示词系统

提示词放在 `agent-gateway` 的 `prompts/<lang>/<feature>.md`，并由 gateway 导出 `contracts/prompts.json` 给宿主（28 个提示词、7 个分组）。查找顺序：`<配置目录>/prompts/<feature>.md`（语言无关的用户覆盖）→ 内置 `Gateway/prompts/<lang>/<feature>.md`（当前语言，缺失时回退 `zh-Hans`）→ 仅翻译保留 L10n 兜底。系统提示词不再以 `role=system` 发送：宿主与 gateway 将系统提示词和正文折叠为单条 user 消息（`---system_prompts` … `---system_prompts`，随后 `---content` … `---content`），系统提示词为空时保持纯正文。

| 分组 | 提示词 |
| --- | --- |
| `translation` | `translate`、`translate_auto` |
| `rss` | `rss_digest`、`rss_summary`、`rss_titles` |
| `memory_summary` | `aggregate`、`merge_cross_batch`、`extract_keywords`、`decide_merge`、`gen_new`、`gen_merge`、`extract_rules`、`prune_rules`、`quality_judge`、`quality_judge_user` |
| `memory_brain` | `entity_extract`、`fact_classify`、`entity_merge`、`contradiction`、`consolidate`、`neuron_link`、`replay_sequence`、`anchor_validate` |
| `memory_anchor` | `anchor_summary` |
| `quality` | `quality_score` |
| `other` | `usage_resolver`、`summarize_text`、`summarize_default_instruction` |

设置 → 提示词模板 按功能分组展示全部提示词，文本域默认填充当前语言的内置正文。存在合法覆盖时显示「已自定义」徽标；存在覆盖或草稿与内置不同时显示小号有边框「恢复默认」按钮，点击后把覆盖文件移入废纸篓。保存前校验占位符与声明的 JSON 输出键，保存后写入 `<配置目录>/prompts/<feature>.md`。Swift 侧提示词下次调用即生效；gateway 侧提示词保存后调用 `POST /api/prompts/reload` 清除 gateway 进程内缓存立即生效。

旧配置 `translation.prompt` 与 `prompts.templates` 会在启动时迁移为覆盖文件并从 `config.yaml` 移除（原文件保留为 `config.yaml.bak`）。

### 项目图与 Agent 寄生模式

`utility -a "<命令>" [--dir <目录>]` 启动 Agent CLI，并在租户状态目录 `<tenant_root>/projects/<sha256(realpath(project_root))[:16]>/graph.sqlite` 维护项目图。宿主启动图索引器、发送 `sync` 对账、通过 FSEvents 镜像文件事件，并向 Agent 子进程导出 `MCP_PORT` / `MINO_BRAIN_MCP_PORT`，供 `project_lookup` 与 `project_impact` 查询。

```bash
utility -a "claude -p 'analyze this module'"
utility --dir ~/myapp -a claude
utility graph --sync [--root <目录>]
```

`utility graph --sync` 只对账图库，不启动 Agent。图库 schema、语言解析器与刷新协议都在 `agent-gateway`。

### 工作区服务网格

当 MCP 服务与网关可用时，每个工作区注册一张服务卡（`kind=workspace`），每 30 秒刷新心跳。仅当主 tmux 窗格前台进程名等于启动命令的首个 token 时，卡片状态才是 `ready`；空 shell 为 `offline`。

| 命令 | 作用 |
| --- | --- |
| `utility workspace enable --workspace <id> [--start-command <cmd>]` | 注册工作区并监听收件箱 |
| `utility workspace disable --workspace <id>` | 停止注册与监听 |
| `utility workspace status [--json]` / `list [--json]` | 查看卡片 |
| `utility workspace send --to <id> --kind notify --text <文本>` | 发送消息 |
| `utility workspace inbox --service <id> [--limit N]` | 读取已投递消息 |

启动命令解析顺序：工作区 `protocol.startCommand` → `workspace.agentCli` → 无。只有解析出命令的工作区可被拉起。`task` / `reply` 消息会以单行提示词注入目标 Agent 会话；`notify` 仍弹系统通知。完整协议见 `.claude/docs/architecture/agent-mesh.md`。

## 换机迁移

旧机器：设置（`⌘,`）→ 数据与迁移 → 导出用户数据…，选择分类并保存 ZIP。除非勾选「包含 API 密钥」，否则密钥会被清空。勾选记忆范围时，ZIP 的 `data/snapshots/memory/` 会携带 Qdrant 热层、归档层与冷层快照（`agent-gateway/memory-snapshot/v1`），导出前强制校验完整性。

新机器：首次启动进入初始化向导。选择 ZIP，按需保留原路径或改选外部目录（含 `mcp.qdrantPath`），选择跳过或覆盖已有文件，然后检测并安装缺失依赖（Homebrew、Python 3.12+、tmux、gateway wheel、嵌入与重排模型）。导入会先校验快照的 schema、embedder 维度与点数，再通过 gateway `memorySnapshot` CLI 或 `/api/memory/snapshot/restore` 恢复；gateway 尚未安装时延迟到安装完成后重试，失败会阻断向导完成。

导入前会把当前配置备份到 `~/.config/utility.backup-<时间戳>/`。回滚：

```bash
ditto ~/.config/utility.backup-<时间戳>/ ~/.config/utility/
```

## 路径

| 路径 | 默认值 | 内容 | 配置项 |
| --- | --- | --- | --- |
| 配置目录 | `~/.config/utility/` | 配置与数据根目录 | — |
| 用户配置 | `~/.config/utility/config.yaml` | 宿主配置 | — |
| 网关配置 | `~/.config/utility/agent-gateway.yaml` | 自动生成的网关原生配置 | — |
| Python venv | `~/.config/utility/mcp-venv/` | 已安装的 gateway wheel 与依赖 | — |
| 笔记目录 | `~/.config/utility/notes/` | 沉淀文章、Skills、Rules | `mcp.knowledgeBasePath` |
| 向量库 | `~/.config/utility/data/qdrant/` | 热/冷向量 | `mcp.qdrantPath` |
| 应用数据 | `~/.config/utility/data.sqlite` | 剪贴板、RSS、任务 | — |
| 记忆图 | `~/.config/utility/memory_graph.sqlite` | 记忆图、事实、锚点、突触 | — |
| 用量库 | `~/.config/utility/token_usage.sqlite` | 代理用量记录 | — |
| 工具输出 | `~/.config/utility/tool_output.sqlite` | 完整工具输出日志 | — |
| 工作区 | `~/.config/utility/workspaces.json` | 布局与工作区列表 | — |
| 模型缓存 | `~/.cache/utility/fastembed/`、`~/.cache/utility/models/` | 嵌入与重排模型 | `mcp.fastembedCacheDir` |
| 日志 | `~/.cache/utility/` | 各进程日志 | — |
| 项目图 | `<tenant_root>/projects/<sha256(realpath(project_root))[:16]>/graph.sqlite` | 符号与调用图 | — |

```bash
tail -f ~/.cache/utility/debug.log                               # 宿主运行日志
tail -f ~/.cache/utility/token_proxy-token-proxy-local.log       # 模型代理
tail -f ~/.cache/utility/server-gateway-edge-local.log           # 网关入口
tail -f ~/.cache/utility/server-memory-worker-local.log          # 记忆 worker
tail -f ~/.cache/utility/server-scheduler-worker-local.log       # 调度 worker
tail -f ~/.cache/utility/summarize.log                           # 每日总结
```

多租户日志按 `GATEWAY_LOG_ROLE` 与租户后缀命名，本地租户后缀为 `local`。

## 配置

`~/.config/utility/config.yaml` 首次启动时由 `Sources/Resources/default-config.yaml` 生成。`utility config --migrate [--dry-run]` 把新版本新增的键合并进现有文件，修正科学计数法标量并保留 `.bak` 备份。

设置窗口（`⌘,`）以 14 个侧边栏分类覆盖 `default-config.yaml` 的全部键（提示词模板页编辑覆盖文件而非 `config.yaml`），提供分组表单、列表/映射编辑器、行内帮助与保存前校验。**设置 → 打开配置** 可原地编辑文件，`⌘↩` 校验并保存。保存时写入 `config.yaml.bak` 并重新生成 `agent-gateway.yaml`。修改 `mcp.*` 或 `modelProxy.*` 后需从菜单栏重启对应服务。

| 配置段 | 作用 |
| --- | --- |
| `app`、`notifications`、`general` | 应用行为、启动、语言、日志、系统代理 |
| `ai` | OpenAI 兼容端点、密钥、模型、超时 |
| `modelProxy` | 代理开关与端口、提供方、工具输出去重、输出过滤、客户端表 |
| `mcp` | 记忆服务、路径、保留策略、神经网、总结、同义词、工具默认值 |
| `search` | 网页搜索运行时限制（`timeoutSeconds`、`parallel`、`concurrency`） |
| `graph` | 项目图开关与语言过滤 |
| `clipboard`、`translation`、`stage`、`terminal`、`workspace` | 各功能配置 |
| `tasks`、`rss` | 定时任务、RSS 订阅与日报 |

```yaml
ai:
  baseURL: "https://api.example.com"
  apiKey: "sk-your-key"
  model: "your-model"
```

项目声明配置固定位于 `<project>/.agent-gateway/config.json`；gateway 项目状态默认位于租户 root 下 `projects/<sha256(realpath(project_root))[:16]>/`（`graph.stateDir`/`GATEWAY_PROJECT_DIR` 仅允许相对路径，命名租户需匹配 `ownership.tenant`，旧项目内 `graph.sqlite` 不迁移）：v1 顶层 `includes`/`excludes`/`languages` 与 v2 `graph.*` 均可读取，并支持 `project`、`ownership`、`memory`（`scope`/`retrievalMode`）与 `llm.providerProfile`；include/exclude 采用 gitignore 风格 glob（`!` 取反、尾 `/`、字符类），非字符串语言项忽略，工作区摘要丢弃邮箱与疑似密钥值。项目须在 gateway 租户 `projects.json` 登记（应用在启动与工作区增删时自动登记 local 工作区并保留手工条目），路径越界返回 `project_path_denied`。LLM profile 在 gateway `agent-gateway.yaml` 的 `llm.profiles`/`llm.defaultProfile` 配置，项目配置与 `X-Gateway-Profile` 只引用 profile 名，密钥由用户配置或 `apiKeyEnv` 提供。utility 桌面应用仅作为本地单租户宿主，不注入 `GATEWAY_TENANTS`；多租户 JWT/成员/supervisor 部署由独立 `agent-gateway` 网关承担。

## 打包

```bash
SIGNING_IDENTITY=<证书名或 SHA1> ./scripts/package-utility.sh
```

脚本会执行干净 release 构建，同步 gateway wheel、提示词与契约，签名二进制，组装 `Utility.app`（含资源 bundle），签名并校验 bundle，最后生成 `Utility-<版本>.dmg`。`VERSION` 是唯一版本来源，每次打包自动递增。gateway 源码优先使用 `GATEWAY_REPO`；未指定时使用同级 `../agent-gateway`（工作区干净时自动拉取），不存在则自动下载并更新到 `~/.cache/utility/packaging/agent-gateway`（可用 `GATEWAY_REMOTE`、`GATEWAY_REF`、`GATEWAY_CACHE` 覆盖）。

`SIGNING_IDENTITY` 可填 `security find-identity -v -p codesigning` 输出的证书名或 SHA1。自签名证书可用于本地；对外分发需要 `Developer ID Application` 证书并公证：

```bash
xcrun notarytool store-credentials "utility-notary" \
  --apple-id "you@example.com" --team-id "TEAMID" --password "app-specific-password"
xcrun notarytool submit Utility-<版本>.dmg --keychain-profile utility-notary --wait
xcrun stapler staple Utility-<版本>.dmg
```

## 开发与验证

架构说明、模块不变量与测试细节见 `.claude/docs/architecture/` 与 `AGENTS.md`。主要检查命令：

```bash
swift build
bash scripts/run-tests.sh
python3 scripts/gen-l10n.py --check
python3 scripts/check-l10n-contract.py
python3 scripts/check-dynamic-access.py
python3 scripts/check-contracts.py
python3 scripts/gen-contracts.py --check
python3 scripts/check-doc-contracts.py
python3 scripts/check-gateway-entries.py --entries ../agent-gateway/contracts/entries.json
bash scripts/e2e-isolated.sh
bash scripts/e2e-settings.sh
```

## 故障排查

| 现象 | 可能原因 | 处理 |
| --- | --- | --- |
| MCP 服务崩溃或无法启动 | Python venv 缺失或损坏 | 重建 `~/.config/utility/mcp-venv` 或重跑初始化向导；查看 `~/.cache/utility/server-<role>-<tenant>.log` |
| 代理不可达（`ECONNREFUSED`） | 代理未启用或 base URL 错误 | 设置 `modelProxy.enabled: true`；确认客户端指向代理端口 |
| OCR 能框选但无结果 | 缺少屏幕录制权限 | 系统设置 → 隐私与安全性 → 屏幕录制 → 开启 Utility 并重启 |
| 热键无反应 | 缺少辅助功能权限或组合键冲突 | 授予辅助功能权限或重新绑定热键 |
| 记忆服务存活但请求超时 | 旧进程占用端口 | 从菜单栏重启；用 `lsof -nP -iTCP -sTCP:LISTEN` 检查 |
| 终端窗口无反应 | 未安装 tmux | `brew install tmux` 后重新打开窗口 |

## 技术栈

| 层 | 选型 |
| --- | --- |
| 语言 | Swift 5.9+（宿主）、Python 3.12+（`agent-gateway`） |
| UI | AppKit 菜单栏、`NSPanel`、SwiftUI 设置页 |
| 存储 | GRDB（SQLite）、Qdrant（本地向量库） |
| 配置 | Yams（YAML） |
| 热键 | Carbon `EventHotKey` |
| OCR | Vision（`VNRecognizeTextRequest`） |
| 终端 | SwiftTerm + tmux |
| 项目图 | gateway tree-sitter 索引器 |
| CLI | swift-argument-parser |

## 许可

MIT — 见 [LICENSE](LICENSE)。
