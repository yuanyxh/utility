# 配置参考

本文列出 Utility 的全部配置项、默认值与常见示例。所有键都可以在设置窗口（`⌘,`）中可视化修改，也可以直接编辑 `~/.config/utility/config.yaml`。

## 配置文件与加载规则

- 用户配置：`~/.config/utility/config.yaml`，首次启动时由内置默认模板生成
- 网关配置：`~/.config/utility/agent-gateway.yaml`，由宿主根据相关配置项自动生成并写入，通常无需手动编辑
- 默认值唯一来源：`Sources/Resources/default-config.yaml`，用户配置只做覆盖
- 设置窗口保存时整份重写 `config.yaml` 并生成 `config.yaml.bak`，YAML 注释会丢失，未知顶层键会保留
- 升级后补齐新版本新增的键并修正科学计数法标量：

```bash
"$(swift build --show-bin-path)/utility" config --migrate --dry-run
"$(swift build --show-bin-path)/utility" config --migrate
```

## 设置窗口

设置窗口左侧有 15 个分类，覆盖全部配置键：

| 分类 | 对应配置段 | 说明 |
| --- | --- | --- |
| 应用 | `app` | 应用形态、启动行为、通知 |
| 通用 | `general`、`ai`、`notifications` | 语言、系统代理、日志、模型接口 |
| 剪贴板 | `clipboard` | 历史保留、热键、轮询、排除应用 |
| 翻译 | `translation` | 翻译与 OCR 热键、语言方向 |
| 暂存 | `stage` | 拖出行为 |
| 终端 | `terminal` | 终端窗口、会话与外观 |
| 项目图 | `graph` | 索引开关与语言 |
| 联网搜索 | `search` | 搜索超时与并发 |
| 模型代理 | `modelProxy` | 代理、上游、路由与内容治理 |
| 安全分类器 | `modelProxy.classifierModel`、`modelProxy.classifierAdapters` 与独立文件 | 分类模型、适配器与 `~/.config/utility/classifier/` 下的 YAML 规则 |
| MCP 服务 | `mcp` | 记忆、检索、神经网、总结与路径 |
| RSS | `rss` | 订阅源、日报与质量评分 |
| 定时任务 | `tasks` | 定时任务列表 |
| 提示词模板 | 独立文件 | 编辑 `~/.config/utility/prompts/<feature>.md` |
| 数据与迁移 | — | 导出用户数据 |

侧栏保持 15 个分类；模型代理、安全分类器、MCP 服务、RSS 与提示词模板等长页面把基础配置留在父页，其余内容收进「更多设置」下的二级子页，子页顶部可返回父页。

保存前会校验取值范围、端口、热键、任务名唯一性、提供方与质量配置等；校验失败不会写盘。提示词模板页写入独立覆盖文件，不进入 `config.yaml`；安全分类器的规则子页写入独立规则文件，并在保存前调用网关校验。

## 应用与通用

| 配置键 | 默认值 | 说明 |
| --- | --- | --- |
| `app.hideDockIcon` | `false` | 为 `true` 时终端窗口关闭后切换为纯菜单栏形态；窗口打开期间仍显示 Dock 图标 |
| `app.showTerminalOnLaunch` | `true` | 启动后自动打开终端工作区 |
| `notifications.enabled` | `true` | 启用系统通知 |
| `general.language` | `''` | 界面与提示词语言，`zh` 或 `en`；空串跟随系统 |
| `general.proxyEnabled` | `false` | 读取并使用 macOS 系统网络代理 |
| `general.logMaxSize` | `10485760` | 单个日志文件轮转阈值（字节） |
| `general.logBackupCount` | `3` | 每个日志保留的轮转备份数量 |

## AI 模型接口

`ai` 配置翻译与网关内置 AI 功能使用的模型名称；请求经本地模型代理按模型名路由。使用前需启用 `modelProxy`，并在提供方的 `models` 或 `aliases` 中配置该模型。

| 配置键 | 默认值 | 说明 |
| --- | --- | --- |
| `ai.model` | `''` | 模型名称；按模型名经模型代理路由，需匹配提供方的 `models` 或 `aliases` |
| `ai.llmTimeout` | `120` | 单次 LLM 推理超时（秒）；`0` 或负数使用内置默认值 |

示例：

```yaml
ai:
  model: 'your-model'
  llmTimeout: 120
```

## 模型代理

`modelProxy` 配置本地反向代理。上游提供方列表不能为空，启用代理时还必须配置 `classifierModel`。

| 配置键 | 默认值 | 说明 |
| --- | --- | --- |
| `modelProxy.enabled` | `false` | 是否启动模型代理 |
| `modelProxy.port` | `0` | 监听端口；`0` 自动选择空闲端口，实际端口见 `~/.config/utility/runtime/proxy.json` |
| `modelProxy.classifierModel` | `''` | 安全分类器请求使用的模型；启用代理时必填，留空时代理拒绝启动 |
| `modelProxy.classifierAdapters` | 内置 Claude Code 适配项 | 安全分类器适配器列表；详见下文 |
| `modelProxy.maxRestarts` | `3` | 进程异常退出后的最大重启次数 |
| `modelProxy.restartDelayMs` | `2000` | 重启前等待时间（毫秒） |
| `modelProxy.toolOutputDedup` | `true` | 把内容逐字节相同的重复工具结果折叠为短提示 |
| `modelProxy.responseAnnotationEnabled` | `true` | 在最终文本回复末尾追加一行改写摘要 |
| `modelProxy.strictRouting` | `false` | 严格路由：用于路由的模型未命中任何提供方的 `aliases` 或 `models` 时返回 400 错误，不回退 `providers[0]` |
| `modelProxy.contextWarnTokens` | `0` | 上下文超过该 token 数时在摘要行提示新开会话；`0` 关闭 |
| `modelProxy.outputFilter.enabled` | `true` | 裁剪过长 shell 工具输出并压缩 JSON |
| `modelProxy.outputFilter.maxBytes` | `0` | 超过该字节数才裁剪；`0` 使用网关默认值 |
| `modelProxy.outputFilter.formatCompress` | `true` | 对 JSON 输出做无损压缩 |
| `modelProxy.outputFilter.foldRepeatedLines` | `false` | 折叠连续重复行（会改变行数，默认关闭） |
| `modelProxy.outputFilter.bypassTools` | `[]` | 不参与输出裁剪的工具名 |
| `modelProxy.outputFilter.shellTools` | `[]` | 额外声明的 shell 类工具名 |
| `modelProxy.outputFilter.rules` | `[]` | 按命令定制的裁剪规则 |
| `modelProxy.pricing.currencySymbol` | `¥` | 费用显示的币种符号，必须为单个字符 |
| `modelProxy.pricing.models` | `[]` | 按上游提供方与真实模型配置的计费公式列表，字段为 `provider`、`model` 与 `formula`；详见[模型计费](guides/model-pricing.md) |

`modelProxy.providers` 是上游提供方列表，每项字段：

| 字段 | 说明 |
| --- | --- |
| `name` | 提供方名称 |
| `url` | 上游地址前缀 |
| `apiFormat` | `anthropic`、`openai` 或 `responses`（OpenAI Responses API） |
| `apiKey` | 转发时替换的密钥；留空则透传客户端密钥 |
| `models` | 该提供方支持的模型列表 |
| `aliases` | 可选，别名到真实模型名的映射，真实模型必须在 `models` 中；别名优先于模型名匹配 |

```yaml
modelProxy:
  enabled: true
  classifierModel: 'your-classifier-model'
  providers:
    - name: example
      url: 'https://api.example.com/anthropic'
      apiFormat: anthropic
      apiKey: 'sk-provider-key'
      models:
        - your-model
      aliases:
        example/your-model: your-model
```

`modelProxy.classifierAdapters` 声明安全分类器适配器；所有适配器共享 `~/.config/utility/classifier/` 下的通用层规则。默认模板内置 Claude Code 适配器，可在设置页启停，也可新增自定义适配器。字段：

| 字段 | 说明 |
| --- | --- |
| `id` | 唯一标识（小写字母、数字、`.`、`_`、`-`，最长 64 个字符） |
| `name` | 显示名称 |
| `builtin` | 是否内置项（内置项不可删除，可停用） |
| `enabled` | 是否启用 |
| `apiFormat` | `anthropic` 或 `openai`，决定本地响应与改写请求格式 |
| `clients` | 客户端匹配列表，字段 `name`、`userAgentContains`、`headerPresent`；任一 UA 子串命中且全部请求头存在 |
| `request` | 请求形态与调整：`bypassRewrites`、`rewritePrompt`、`localOnly`、`disableThinking`、`minMaxTokens`、`temperature`、`maxMessages`、`allowStream`、`allowTools` |

`request` 的升级行为可单独调整：

| 设置 | 行为 |
| --- | --- |
| `rewritePrompt` | 设为 `false` 时升级请求不做精简改写，直接发送客户端原始请求 |
| `temperature` | 分类请求采样温度（0 到 1，默认 `0`） |
| `localOnly` | 设为 `true` 时本地规则引擎全量接管，未命中、升级/询问、动作无法提取或本地引擎异常均按默认拦截分类返回拦截裁决，不请求上游模型（默认 `false`） |
| `extract` | 动作提取：`messageRole`、`textBlockType`、`transcriptStartTag`、`transcriptEndTag`、`skipKeys` |
| `response` | 裁决解析：`severityTag`、`categoryTag`、`thinkingTag`、`threshold`、`maxSeverity`、`categoryPattern`、`passStopReasons`、`refusalStopReason`、`defaultBlockCategory` |
| `rewriteInstruction` | 可选；升级到上游时的指令覆盖，留空使用共享 `rewrite.yaml` |

`modelProxy.clientText` 登记客户端自动注入的续写、摘要前缀与标签，用于从用户输入中剔除：

| 配置键 | 默认值 | 说明 |
| --- | --- | --- |
| `modelProxy.clientText.replaceDefaults` | `false` | 为 `true` 时仅使用下方列表 |
| `modelProxy.clientText.continuationPrefixes` | `[]` | 续写提示前缀 |
| `modelProxy.clientText.summaryPrefixes` | `[]` | 摘要前缀 |
| `modelProxy.clientText.injectedTags` | `[]` | 客户端注入的标签 |

完整用法与路由规则见[模型代理指南](guides/model-proxy.md)。

## MCP 服务

| 配置键 | 默认值 | 说明 |
| --- | --- | --- |
| `mcp.enabled` | `true` | 是否启动 MCP 记忆服务与工作区 Mesh |
| `mcp.port` | `0` | 服务端口；`0` 自动选择空闲端口，实际端口见 `~/.config/utility/runtime/gateway-edge.json` |
| `mcp.qdrantPath` | `''` | 本地 Qdrant 数据目录；空串使用 `~/.config/utility/data/qdrant/` |
| `mcp.knowledgeBasePath` | `''` | 笔记目录；空串使用 `~/.config/utility/notes/` |
| `mcp.noteExcludeDirs` | `[]` | 不扫描的笔记目录名或路径片段 |
| `mcp.noteExtensions` | `[]` | 笔记扩展名；空列表使用内置通用集合 |
| `mcp.fastembedCacheDir` | `''` | 嵌入模型缓存目录；空串使用 `~/.cache/utility/fastembed/` |
| `mcp.embedderModel` | `''` | 嵌入模型名称；空串使用网关内置默认模型，换模型后需重建向量数据 |
| `mcp.embedderIdleUnloadSeconds` | `600` | 空闲卸载模型的时间（秒）；`0` 常驻 |
| `mcp.memoryProtectImportance` | `0` | 重要度达到该值的记忆不会被归档或覆盖；`0` 关闭 |
| `mcp.memoryMaxContentChars` | `0` | 单条记忆软长度上限（字符）；`0` 不限 |
| `mcp.memoryMaxSummaries` | `0` | 活跃总结折叠上限；`0` 不折叠 |
| `mcp.memoryMaxSummariesPerEpisode` | `0` | 单个 episode 的总结上限；`0` 不折叠 |
| `mcp.backupRetentionDays` | `5` | 程序创建的数据库备份保留天数，超过后每日移入废纸篓；`0` 在下一次清理时全部移走 |
| `mcp.rankSignalRecency` | `0` | 检索排序的时近性权重（0–1）；`0` 关闭 |
| `mcp.rankSignalAccess` | `0` | 检索排序的访问频率权重（0–1） |
| `mcp.rankSignalQuality` | `0` | 检索排序的质量权重（0–1） |
| `mcp.summaryEnabled` | `true` | 是否注册每日记忆总结任务 |
| `mcp.summaryHour` | `17` | 每日总结的小时（0–23） |
| `mcp.excludeTags` | `['consolidated']` | 不沉淀进知识库的标签 |
| `mcp.synonyms` | `{}` | 查询同义词扩展表，键命中时追加值中的空白分隔词 |
| `mcp.toolDefaults` | `{}` | 工具参数默认值增量，如 `recall: {limit: 6}` |
| `mcp.maxRestarts` | `3` | 服务进程崩溃最大重启次数 |
| `mcp.restartDelayMs` | `2000` | 重启延迟（毫秒） |

`mcp.neuron` 控制联想记忆神经网：

| 配置键 | 默认值 | 说明 |
| --- | --- | --- |
| `mcp.neuron.enabled` | `true` | 启用联想检索与全部网络写入 |
| `mcp.neuron.build` | `true` | 每日建边任务 |
| `mcp.neuron.maintenance` | `true` | 维护任务 |
| `mcp.neuron.maxDepth` | `3` | 关联扩散深度 |
| `mcp.neuron.beam` | `5` | 每层扩散保留的候选数 |
| `mcp.neuron.activationFloor` | 见默认模板 | 扩散激活下限，低于该值不继续扩散 |
| `mcp.neuron.archiveDays` | `180` | 归档前的保留天数 |
| `mcp.neuron.trashDays` | `30` | 回收前的保留天数 |
| `mcp.neuron.llmPairs` | `100` | 建边任务的 LLM 复核对数 |
| `mcp.neuron.reviewConcurrency` | `1` | 复核并发数 |
| `mcp.neuron.orphanSweep` | `200` | 日任务孤立神经元补扫上限；`0` 关闭 |
| `mcp.neuron.orphanLlmPairs` | `40` | 孤立补扫的 LLM 复核对数 |

`mcp.brain` 是网关原生开关，写入 `agent-gateway.yaml`：

| 配置键 | 默认值 | 说明 |
| --- | --- | --- |
| `mcp.brain.pairMode` | `v3` | 记忆配对算法 |
| `mcp.brain.sparseFloor` | `0.0` | 稀疏码相似度下限；`0` 关闭 |
| `mcp.brain.attractor` | `true` | 相关记忆聚集为主题簇 |
| `mcp.brain.forgetting` | `true` | 长期未使用的关联按时间衰减 |
| `mcp.brain.buffer` | `true` | 新记忆先暂存再入图 |
| `mcp.brain.replay` | `true` | 定期重放高频关联 |
| `mcp.brain.semantic` | `true` | 使用向量语义相似度建联 |

修改 `mcp.*` 后从菜单栏的 MCP 菜单重启服务；`mcp.enabled` 控制整条记忆与 Mesh 链路。

## 联网搜索与项目图

| 配置键 | 默认值 | 说明 |
| --- | --- | --- |
| `search.runtime.timeoutSeconds` | `25` | 一轮搜索的总时间上限（秒） |
| `search.engines.adFilters` | 4 条默认广告域名正则 | 通用 URL 过滤正则数组，对所有搜索引擎生效 |
| `read.minChars` | `200` | 网页读取正文最短字符数，短于该值丢弃 |
| `search.runtime.parallel` | `false` | 是否并行调度多个搜索引擎 |
| `search.runtime.concurrency` | `4` | 并行时的最大并发数（1–8） |
| `graph.enabled` | `true` | 在 Agent 模式与工作区中建立项目图 |
| `graph.languages` | `[]` | 要索引的语言；空列表使用全部内置解析器（swift、python、typescript、javascript、vue、java、kotlin、objc） |

## 剪贴板、翻译与暂存

| 配置键 | 默认值 | 说明 |
| --- | --- | --- |
| `clipboard.maxDays` | `3` | 历史保留天数 |
| `clipboard.excludeApps` | `['SecurityAgent', 'KeychainAccess']` | 不记录的来源应用名称 |
| `clipboard.hotkey` | `cmd+shift+c` | 打开剪贴板历史的热键；修改后重启生效 |
| `clipboard.pollInterval` | `0.3` | 剪贴板轮询间隔（秒） |
| `translation.hotkey` | `option+d` | 翻译选中文本的热键；修改后重启生效 |
| `translation.hotkeyOCR` | `option+s` | OCR 取词翻译的热键；修改后重启生效 |
| `translation.sourceLang` | `auto` | 原文语言；`auto` 自动检测 |
| `translation.targetLang` | `auto` | 目标语言；`auto` 在首选与次选语言间判断 |
| `translation.firstLang` | `zh` | 自动模式的首选语言，不能为 `auto` |
| `translation.secondLang` | `en` | 自动模式的次选语言，不能为 `auto` |
| `stage.moveOnDragOut` | `true` | 允许拖出到 Finder 时移动原文件；`false` 只复制 |

## 定时任务

`tasks` 是任务数组，每项字段：

| 字段 | 说明 |
| --- | --- |
| `name` | 任务名，需唯一 |
| `trigger` | 5 段 Cron 表达式，如 `0 10 * * *` |
| `exec` | 执行内容，可写字符串自动推断，或写 `{type, command}` |
| `enabled` | 是否启用，默认 `true` |
| `mode` | `cron`（默认）或 `manual`（只能手动运行） |

`exec.type` 支持 `sh`（`/bin/bash -c`）、`js`（`osascript -l JavaScript`）、`py`（`python3 -c`）、`shortcuts`（`shortcuts run <名称>`）。写成字符串时按以下规则推断：以 `.sh` 结尾或多行文本按 `sh`；含 `Application(` 或以 `.js` 结尾按 `js`；含 `def `、`import ` 或以 `.py` 结尾按 `py`；其余单行文本按 `shortcuts`（快捷指令名称）。

```yaml
tasks:
  - name: daily-report
    trigger: '0 18 * * *'
    exec:
      type: sh
      command: /Users/example/scripts/daily-report.sh
    enabled: true
    mode: cron
  - name: open-shortcut
    trigger: '0 9 * * 1-5'
    exec: My Shortcut Name
    enabled: true
    mode: manual
```

详见[定时任务指南](guides/scheduled-tasks.md)。

## 终端与工作区

| 配置键 | 默认值 | 说明 |
| --- | --- | --- |
| `terminal.enabled` | `true` | 启用终端工作区；关闭后终端相关归档范围不可选 |
| `terminal.hotkey` | `option+space` | 显示或隐藏终端窗口的热键；修改后重启生效 |
| `terminal.shell` | `''` | 终端 Shell 路径；空串使用 `$SHELL` |
| `terminal.workingDirectory` | `''` | 初始工作目录；空串使用用户主目录 |
| `terminal.fontSize` | `12` | 终端字体大小 |
| `terminal.maxSessions` | `20` | 最大会话数 |
| `terminal.restoreSessions` | `true` | 重启后恢复上次会话 |
| `terminal.alwaysOnTop` | `false` | 终端窗口置顶；修改后重启生效 |
| `workspace.agentCli` | `''` | 被 `service_start` 拉起时运行的 Agent 命令，例如 `/opt/homebrew/bin/claude --continue`；工作区自身 `protocol.startCommand` 优先 |

## RSS

| 配置键 | 默认值 | 说明 |
| --- | --- | --- |
| `rss.feeds` | `[]` | 订阅源数组，每项含 `name`、`url`、`tags` |
| `rss.daily.enabled` | `false` | 是否注册每日日报任务 |
| `rss.daily.cron` | `0 10 * * *` | 5 段 Cron；空串表示只能手动触发 |
| `rss.daily.outputDir` | `''` | 日报输出根目录；空串使用 `<笔记目录>/RSS` |
| `rss.daily.markRead` | `true` | 日报完成后把已收录条目标记为已读 |
| `rss.daily.maxConcurrency` | `4` | 正文并发抓取数 |
| `rss.daily.articleMaxChars` | `12000` | 单篇正文预算（字符） |
| `rss.daily.previewChars` | `800` | 日报中正文预览截断长度 |
| `rss.daily.filterBatch` | `40` | 预筛批大小 |
| `rss.daily.summaryBatch` | `4` | 摘要批大小 |
| `rss.daily.maxAgeDays` | `7` | 只处理最近 N 天发布的条目；`0` 不限 |
| `rss.daily.maxDigestLinks` | `10` | 索引页最多展开的外链数 |
| `rss.daily.fetchTimeout` | `20` | 单次抓取超时（秒） |
| `rss.daily.llmTimeout` | `120` | 日报 LLM 调用超时（秒） |
| `rss.daily.filterTypes` | `[]` | 自定义过滤类型文本，命中即过滤 |
| `rss.daily.quality.profile` | `default` | 质量评分 profile |
| `rss.daily.quality.threshold` | `60` | 保留条目的最低分数（0–100） |
| `rss.daily.quality.maxChars` | `12000` | 送评分器的正文字符数 |
| `rss.daily.quality.timeout` | `180` | 评分超时（秒） |
| `rss.daily.quality.batchSize` | `20` | 评分批大小 |
| `rss.daily.quality.maxItems` | `0` | 单次评分条数上限；`0` 不限 |
| `rss.daily.quality.onError` | `keep` | 评分失败策略：`keep` 或 `filter` |

```yaml
rss:
  feeds:
    - name: Example Feed
      url: 'https://example.com/feed.xml'
      tags:
        - tech
  daily:
    enabled: true
    cron: '0 10 * * *'
    quality:
      threshold: 60
      onError: keep
```

详见 [RSS 日报指南](guides/rss.md)。
