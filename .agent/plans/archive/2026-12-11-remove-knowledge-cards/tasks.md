# 任务清单

## utility 仓

- [x] T1 删除 `Sources/Knowledge/` 四个 Swift 文件（移入废纸篓备份目录）
- [x] T2 `AppDelegate`：移除 knowledgePanel 属性、注入、start、rearm、热键注册
- [x] T3 `MenuBarManager`：移除菜单项、刷新、显示/补货动作、任务子菜单补货条目
- [x] T4 `Constants`：移除 knowledgeDatabase、UDKey.knowledge*、GatewayEntry.knowledgeRefill、EnvKeys.knowledge*
- [x] T5 `ConfigTypes`：移除 KnowledgeConfig、KnowledgeTopicSeed、AppConfig.knowledge
- [x] T6 `SettingsView`/`SettingsModel`：移除知识设置分区、校验与本地化引用
- [x] T7 归档：`ArchiveTypes`/`ArchiveScope`/`ConfigArchive`/`ExportModel`/`SetupModel`/`ArchiveCheckCommand` 移除 knowledge 范围与 liked 角色
- [x] T8 `PythonScriptRunner`：移除 knowledgeEnvironment 与两个注入点
- [x] T9 `GatewayConfigWriter`：移除 knowledge 键写入
- [x] T10 l10n：删除 knowledge 相关键；重新生成 L10nKeys.swift；契约 0 warning
- [x] T11 `default-config.yaml`：删除 knowledge 段
- [x] T12 文档：CLAUDE.md/AGENTS.md/README.md/README.zh.md 移除知识面板条目；knowledge-panel.md 移入废纸篓

## agent-gateway 仓（跨仓，经 mesh 服务委托）

- [x] T13 删除 `services/knowledge/`、`scripts/knowledge_refill.py`、`prompts/*/knowledge_*.md`、`tests/test_knowledge_*.py`
- [x] T14 `config.py` 删除 knowledge_* 函数；`config_compat.py` 删除 knowledge 映射与 legacy 判据；同步测试
- [x] T15 `contracts/entries.json` 删除 knowledgeRefill；`contracts/env.json` 移除 KNOWLEDGE_*；`cli/contracts.py` 同步

## 生产配置

- [x] T16 `~/.config/utility/config.yaml` 删除 knowledge 段（已备份，YAML 校验通过）
- [x] T17 `~/.config/utility/agent-gateway.yaml` 删除 knowledge 键（已备份，JSON 校验通过）

## 验证与审查

- [x] T18 swift build 通过；swift build --build-tests 通过
- [x] T19 gen-l10n --check + check-l10n-contract 通过（330 keys，0 warning）
- [x] T20 agent-gateway 受影响的 77 例测试通过；跨仓回执：ruff 通过、unittest 1006 例通过（2 skipped）
- [x] T21 code_review 单遍审查完成（子代理因分类器不可用未派发），未发现跨过上报下界的缺陷
- [x] T22 用户追加：`~/.config/utility/knowledge.sqlite` 移入 `~/.Trash/knowledge.sqlite.20261211_135302`（2026-12-11 13:52）
