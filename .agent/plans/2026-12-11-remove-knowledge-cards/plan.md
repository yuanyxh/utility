# 下线知识卡片功能

用户指令（2026-12-11）：「知识卡片的作用没体现出来，移除所有相关代码配置，生产配置，数据库/表；改完 review，已保存文章数据不处理。」

## 范围

移除知识面板/知识卡片功能的全部代码、配置、生产配置与建表定义。

**保留**：`~/.config/utility/knowledge.sqlite` 及其中已保存数据（不 DROP、不删文件）；`Sources/Resources/markdown/` 与 `MarkdownPreviewView`（工作区编辑器复用）。数据导出中的知识卡片范围一并移除，磁盘数据不动。

## 现状证据

- Swift：`Sources/Knowledge/{KnowledgeService,KnowledgePanelController,KnowledgeStore,KnowledgeMarkdownView}.swift`
- 接线：`AppDelegate.swift:9,68-70,80,209-210,321-325`，`MenuBarManager.swift:12,20,104-107,148,156-185,443-454`
- 配置：`ConfigTypes.swift:679-736`（KnowledgeConfig/KnowledgeTopicSeed）、`default-config.yaml:327-354`
- 常量：`Constants.swift:20-21,73-77,91,117-123`
- 设置：`SettingsView.swift:74-92`、`SettingsModel.swift:93-96,104`
- 归档：`ArchiveTypes.swift:7`、`ArchiveScope.swift:12-13,82-83,107-110,144-147`、`ConfigArchive.swift:439-440,787-788`、`ExportModel.swift:50`、`SetupModel.swift:80`
- 环境注入：`PythonScriptRunner.swift:142,240-259,370`
- 配置写入：`GatewayConfigWriter.swift:32,151-159`
- Python：`agent-gateway/src/agent_gateway/services/knowledge/`、`scripts/knowledge_refill.py`、`config.py:427-441`、`config_compat.py:9,20-22,82-86`、`prompts/{zh-Hans,en}/knowledge_*.md`、`tests/test_knowledge_*.py`
- 生产配置：`~/.config/utility/config.yaml` 的 `knowledge:` 段；`~/.config/utility/agent-gateway.yaml` 的 `knowledge` 键
- 数据库表：`knowledge.sqlite` 的 `topics/concepts/fragments/cards`，schema 唯一所有者是 `knowledge_pool.py`

## 任务与验证

见 `tasks.md`。验证命令：

1. `cd /Users/<user>/Documents/demo-workspace/projects/utility && swift build`
2. `python3 scripts/gen-l10n.py --check && python3 scripts/check-l10n-contract.py`
3. `python3 scripts/check-gateway-entries.py --entries Sources/Gateway/entries.json`（打包前）；源契约同步 `agent-gateway/contracts/entries.json`
4. agent-gateway 仓：`python3 -m unittest discover -s tests -p 'test_*.py'` 或仓内既定测试命令
5. `sqlite3 ~/.config/utility/knowledge.sqlite ".tables"` 仍返回原表（数据未处理）

## 风险与回滚

- 风险：`L10n.Knowledge.*` 被归档代码引用；删除 JSON 键前必须先改引用，否则生成校验失败。
- 风险：`ArchivableScope` 的 `.knowledge` 移除会影响 `ArchiveCheckCommand` 自检断言，需同步改写。
- 回滚：所有被删文件移动到 `~/.Trash/utility-knowledge-removal-<时间戳>/`，按原目录结构可整体移回；未提交任何 git 变更。
- 跨仓：agent-gateway 为独立仓，改动前先尝试 mesh 服务委托；服务不可用时逐项记录待执行清单。

## 不做

- 不删除 `knowledge.sqlite` 与已有卡片/文章数据（用户指定）。
- 不提交任何代码（用户未授权提交）。
- 不改 `mcp.knowledgeBasePath` / notes / memory 相关能力（与知识卡片无关）。

## 后续修正（2026-12-11 13:52）

用户追加指令：删除 `~/.config/utility/knowledge.sqlite`。已按删除规则移入 `~/.Trash/knowledge.sqlite.20261211_135302`，未物理销毁；上文的「保留 knowledge.sqlite」与「不做：不删除…」由本条覆盖。
