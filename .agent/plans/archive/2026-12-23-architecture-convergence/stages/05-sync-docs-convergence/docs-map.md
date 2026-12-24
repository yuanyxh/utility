# 阶段 5 文档映射（旧 CLAUDE.md → 新位置）

旧文件：2026-12-24 改写前的 `.claude/CLAUDE.md`（202 行）。新文件：139 行，不变量保留在入口或对应架构文档。

| 旧条目（旧行） | 内容摘要 | 新位置 | 处理 |
|---|---|---|---|
| 项目概述（5-12） | 菜单栏/面板/热键/存储/OCR 列表；regular/Dock 行为 | `CLAUDE.md` 项目概述；`.claude/docs/architecture/overview.md`、`panel-ui.md`、`terminal.md` | 入口压缩，功能清单留在 overview；regular/hideDockIcon 行为在 panel-ui.md 与 terminal.md |
| Git 流程（14-18） | 测试后提交、暂存区、同步检查 | `CLAUDE.md` Git 流程 | 保留 |
| Build（20-25） | 构建命令、产物路径、bundle 漏拷事故 | `CLAUDE.md` Build；`build.md` | 事故细节留在 build.md，入口保留命令与硬失败规则 |
| 核心架构（27-33） | 分层、EventBus、workspaces、契约/data 契约 | `CLAUDE.md` 核心架构；`contracts.md`、`workspace.md`、`config.md` | 入口精简；workspaces 损坏隔离/轮询补入 workspace.md；data 契约归档清单在 CLAUDE 保留；生成器数更新 8 |
| 模块文档表（35-56） | 18 个模块入口 | `CLAUDE.md` 模块文档段 | 由 18 行表格压成 2 行链接段，文件名与模块不变 |
| 面板与 UI（60-71） | 面板/事件/粘贴/热键/Stage/i18n/MCP SSE | `CLAUDE.md` 面板与 UI；`panel-ui.md`、`mcp-server.md` | 入口保留全部不变量，细节留架构文档 |
| 配置与设置（73-75） | 配置键同步清单、隔离验证 | `CLAUDE.md` 配置与设置；`config.md` | 保留 |
| 类型化边界（77-79） | ConfigValue、动态访问门禁 | `CLAUDE.md` 类型化边界；`config.md` | 保留 |
| 符号提取（81-82） | deps.sqlite 移除、graph.sqlite | `CLAUDE.md`；`project-graph.md` | 保留 |
| Python 运行时（84-95） | env 双注入、端口缓存、崩溃/退出、健康、entry、wheel | `CLAUDE.md` Python 运行时；`python-runtime.md`、`python-layout.md`、`contracts.md` | 入口压缩；`stopAndWait` 退出不变量补入 python-runtime.md；wheel/extras/开发态开关留在 python-layout.md |
| Token Proxy（97-107） | Accept-Encoding、注入/插入、注记、分类器、映射、路由 | `CLAUDE.md` Token Proxy；`token-proxy.md` | 入口压缩；`STOP_REASON_MAP_REVERSE` 与 `PROVIDER_PATH_MAP` 名称补入 token-proxy.md |
| LLM 调用与提示词（109-123） | llm_client、稳定性、折叠、提示词目录/契约、工具文案、翻译 | `CLAUDE.md` LLM 调用与提示词；`llm-and-prompts.md` | 入口压缩；提示词 `group_metadata` 说明更新；翻译 `thinking`/重试与 `context` 规则补入 llm-and-prompts.md |
| MCP 服务（125-140） | 覆盖/归档/快照/调度/同义词/默认值/参数/网页工具/渲染 | `CLAUDE.md` MCP 服务；`mcp-server.md`、`portability.md`、`memory-brain.md` | 入口压缩；`node_meta` 白名单与渲染兜底补入 mcp-server.md；`MemorySnapshotValidator` 补入 portability.md |
| Agent Mesh（142-145） | 服务卡、消息注入、TUI 两步注入 | `CLAUDE.md` Agent Mesh；`agent-mesh.md` | 保留；两步 `Enter` 不变量补入 agent-mesh.md |
| 记忆神经网（147-156，含超长锚点条） | 质心/建边/时间戳/重要性/v7-v10 锚点/召回 | `CLAUDE.md` 记忆神经网；`memory-brain.md`、`retrieval.md` | 入口压缩为 5 条；v6→v7/v7→v8 迁移与 `pre-v7`/`pre-v8` 备份/`idx_edges_fact_anchor`、`functional` 单值槽、`unjudged_count`、摘要不注入 recall 均已写入 memory-brain.md；词面兜底与别名已在 retrieval.md |
| 设计原则（158-174） | 最小暴露/解耦/单一调用/拒绝猜测 | `CLAUDE.md` 设计原则；`overview.md` 与各模块文档 | 入口压缩为 4 条 |
| Agent 基座（176-184） | 状态/决策/环境/领域/规则/技能/知识/体检 | `CLAUDE.md` Agent 基座 | 保留 |
| 维护约束（186-194） | 过拟合/隐私/learn/steward/sandbox/冲突/证据分级/升级 | `CLAUDE.md` 维护约束 | 保留 |
| 未来规划（196-202） | 仓边界/Orchestrate/devflow/移植 | `CLAUDE.md` 未来规划 | 保留 |

## 模块文档表逐行映射

| 旧行 | 文档 | 新位置 |
|---|---|---|
| 39 | `python-layout.md` | `CLAUDE.md` 模块文档段 |
| 40 | `panel-ui.md` | 同上 |
| 41 | `python-runtime.md` | 同上 |
| 42 | `token-proxy.md` | 同上 |
| 43 | `llm-and-prompts.md` | 同上 |
| 44 | `mcp-server.md` | 同上 |
| 45 | `agent-mesh.md` | 同上 |
| 46 | `project-graph.md` | 同上 |
| 47 | `overview.md` | 同上 |
| 48 | `terminal.md` | 同上 |
| 49 | `workspace.md` | 同上 |
| 50 | `config.md` | 同上 |
| 51 | `contracts.md` | 同上 |
| 52 | `portability.md` | 同上 |
| 53 | `build.md` | 同上 |
| 54 | `rss.md` | 同上 |
| 55 | `retrieval.md` | 同上 |
| 56 | `memory-brain.md` | 同上 |
