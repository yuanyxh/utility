# AI 记忆与 MCP

Utility 内置一个本地 MCP 服务，为 Agent 客户端提供记忆写入与检索、记忆锚点、记忆图、网页搜索与读取、项目符号图以及工作区协作工具。服务端代码位于 `agent-gateway` 仓，常用数据保存在本机。

## 启动与接入

默认 `mcp.enabled: true`。应用启动后按 `memory-worker → scheduler-worker → gateway-edge` 启动服务，状态显示在菜单栏「MCP 服务」中。默认端口从 `9001` 起自动选择空闲端口，实际端口写入运行文件：

```bash
cat ~/.config/utility/runtime/gateway-edge.json
curl http://127.0.0.1:9001/health
```

把 MCP 客户端指向该服务（Streamable HTTP，路径 `/mcp`）：

```bash
claude mcp add --transport http utility-memory http://127.0.0.1:9001/mcp
```

如果端口不是 `9001`，替换为运行文件中的 `port`。修改 `mcp.*` 配置后，从菜单栏「MCP 服务 → 重启服务」使其生效。

## 记忆分层

| 层 | 存储 | 内容 |
| --- | --- | --- |
| 热层（hot） | mem0 + 本地 Qdrant | 原始记忆条目，可检索、可覆盖、可归档 |
| 冷层（cold） | Qdrant 聚合集合 | 聚合摘要 |
| 笔记（notes） | 笔记目录下的 Markdown 与文本 | 沉淀的知识文章、规则与技能 |

- 覆盖旧记忆时先把新记忆写入，再软标记旧条目（`superseded`），不会直接删除历史
- 归档 pass 会把热层归档点物理迁出到同存储的 `<hot>_archive` 集合
- 记忆图保存在 `~/.config/utility/memory_graph.sqlite`，包含版本链、episode 分组、事实边、记忆锚点与联想神经网
- 记忆锚点把有长期证据的实体（包括跨语种归一化的自我锚点）晋升为锚点，并在 `recall` 与 `anchor_get` 中注入受限的事实画像

## 工具列表

| 工具 | 用途 |
| --- | --- |
| `remember` / `remember_batch` | 写入一条或一批记忆 |
| `recall` | 分层检索记忆、锚点与关联项 |
| `memory_get` / `memory_expand` | 读取单条记忆全文；沿神经网关联扩展 |
| `memory_graph` | 沿版本、episode、来源、矛盾、事实或突触边查询 |
| `anchor_get` / `anchor_list` | 读取单个锚点画像 / 列出活跃锚点 |
| `catch_up` | 分页拉取近期记忆与进展 |
| `forget` / `set_memory_processed` | 作废记忆 / 更新处理位 |
| `project_lookup` / `project_impact` | 查找项目符号与多跳影响分析 |
| `websearch_engine` / `read_url` | 多引擎网页搜索 / 网页转 Markdown |
| `tool_resource` | 读取 skill 的附属 references 或 scripts |
| `service_list`、`service_send`、`service_inbox`、`service_start`、`service_heartbeat`、`service_probe`、`service_register`、`service_deregister` | 工作区 Mesh 服务卡与消息 |

### 调用示例

`remember` 写入一条带上下文的记忆：

```json
{
  "content": "项目使用 SwiftPM 管理依赖，发布通过 package-utility.sh 打包",
  "context": "排查构建脚本时确认",
  "importance": 7,
  "tags": ["build", "release"]
}
```

`recall` 用关键词或语义描述检索（`keywords` 为主查询，`query` 可选）：

```json
{
  "keywords": ["发布", "打包脚本"],
  "query": "发布流程使用哪个脚本",
  "limit": 6
}
```

`recall` 会区分已证实结果、候选与锚点信息，并提示未找到或证据不足；`websearch_engine` 与 `read_url` 的结果带有可关联的请求标识，便于在日志中追查。

### 记忆神经网与检索

- 写入后的记忆按 episode 分组为神经元，日任务建立加权突触，检索时按图扩散与吸引子补充关联上下文；相关配置在 `mcp.neuron.*` 与 `mcp.brain.*`
- `recall` 默认启用本地交叉编码器重排，模型缺失时自动降级为融合排序，不影响检索
- 检索分词使用词面与语义两路；同义词表只来自 `mcp.synonyms`，没有内置词表

## 笔记目录

笔记目录由 `mcp.knowledgeBasePath` 指定，默认 `~/.config/utility/notes/`：

| 路径 | 含义 |
| --- | --- |
| `MCP/Skills/` | 动态 MCP 工具：每个 `.md` 或包含 `SKILL.md` 的目录注册为一个工具 |
| `MCP/System_Prompts.md` | 模型代理注入到每轮真实用户消息的规则文本 |
| `wiki/Rules/` | 每日总结提炼出的规则源 `norms_*.rules` 与编译规则页 `norms_*.md`；旧 `MCP/Rules/` 已停用 |
| `wiki/` | 每日总结产出：按主题分目录存放的沉淀文章与中间产物；`Extracts/` 已停用 |
| 其他 `*.md` | 沉淀的知识文章，参与笔记检索 |

旧版 `Extracts/` 已停用。存量内容迁移时先在笔记目录内创建 `.bak-extracts-migration-<时间戳>-<随机后缀>` 整目录备份，再按批校验迁入 `wiki/` 并输出校验报告；迁移不删除源文件，人工确认报告后再把旧 `Extracts/` 移入废纸篓。出处优先取文内显式标注，其次依据笔记仓库的提交记录回填；仅当两者都缺失或正文明确标注当前内容不可信时，页面才标记为陈旧并排除检索，已修复的历史质检留痕不影响检索。如需回退，先停止服务，从该备份恢复 `Extracts/`，把 `wiki/` 与 `_ports/` 移入废纸篓，并回退到当前已部署基线（不得丢弃代理互操作修复）后再启动宿主；旧版会扫描 `wiki/` 并把页面头部元信息当作笔记正文，因此停服是回退的前置条件。

`examples/zh-Hans/MCP/` 与 `examples/en/MCP/` 提供 `System_Prompts.md` 与示例 skills（`check`、`health`、`hunt`、`skill-creator`、`think`、`ui`），可复制到笔记目录作为起点。

目录型 skill 可包含 `references/`、`agents/`、`scripts/`，Agent 通过 `tool_resource` 读取其附属文件。笔记扫描范围与扩展名由 `mcp.noteExcludeDirs`、`mcp.noteExtensions` 控制。

## 每日记忆总结

当 `mcp.enabled` 与 `mcp.summaryEnabled` 为真时，内置任务 `mcp-summary` 每天在 `mcp.summaryHour`（默认 17:00）运行：

1. 聚类近期记忆
2. 过滤低质量内容，提炼为笔记目录下的 Markdown 文章
3. 抽取持久规则写入 `wiki/Rules/norms_*.rules` 并编译为规则页
4. 记录最近一次运行时间与状态，日志在 `~/.cache/utility/summarize.log`

带有 `mcp.excludeTags`（默认 `consolidated`）标签的记忆不会再次沉淀，避免对总结做总结。同一天重复触发有 6 小时间隔限制。手动触发方式：菜单栏 → 任务 → `mcp-summary`。

## 配置要点

完整键列表见[配置参考](../configuration.md#mcp-服务)。常用的 MCP 配置：

```yaml
mcp:
  enabled: true
  port: 0
  knowledgeBasePath: ''
  qdrantPath: ''
  embedderModel: ''
  summaryEnabled: true
  summaryHour: 17
  synonyms:
    '发布 部署': 'release deploy'
  toolDefaults:
    recall:
      limit: 6
```

- `mcp.synonyms`：查询命中键时把空白分隔的值加入检索词；重启服务生效
- `mcp.toolDefaults`：工具参数默认值的增量覆盖（内置表在 gateway 仓），重启服务生效
- `mcp.embedderModel`：更换嵌入模型后需要重建已有向量与质心，否则检索结果可能明显变差；换模型前先备份并参考 gateway 仓的维护脚本

## 健康检查与日志

```bash
cat ~/.config/utility/runtime/gateway-edge.json
curl http://127.0.0.1:9001/health
tail -f ~/.cache/utility/server-gateway-edge-local.log
tail -f ~/.cache/utility/server-memory-worker-local.log
tail -f ~/.cache/utility/server-scheduler-worker-local.log
```

服务不可用时先查看日志；如果 venv 损坏，可以移走 `~/.config/utility/mcp-venv` 后重启应用，使其重新安装内置 wheel。
