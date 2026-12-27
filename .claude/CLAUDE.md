# Utility（Claude Code 入口）

**必须基于事实而不是猜测**

本项目权威 Agent 契约是仓库根目录的 `AGENTS.md`。每次会话先读 `AGENTS.md` 与 `.agent/status.md`（只读当前目标与阻塞），再按任务命中加载对应规则与模块文档；本文件不复制规则正文。

## 加载策略

| 内容 | 位置 |
| --- | --- |
| 常驻约束、模块文档索引、验证命令 | `AGENTS.md` |
| 模块实现细节与不变量（改前必读） | `.claude/docs/architecture/` |
| 规则权威正文（路径规则入口 `.claude/rules/`） | `.agent/rules/` |
| 技能权威正文（入口 `.claude/skills/`） | `.agent/skills/<name>/SKILL.md` |
| 当前目标、计划、决策与教训 | `.agent/status.md`、`.agent/plans/`、`.agent/decisions.md`、`.agent/lessons.md` |
| 面向人的文档 | `docs/zh/`、`docs/en/`；根目录 `README*.md` 只是总纲 |

## 每次改动必须遵守

- 提交、推送、合并、删除与外部发送前取得用户明确授权；用户测试通过后才提交，只提交暂存区。
- 修改前读对应模块文档（`.claude/docs/architecture/`）；不变量与事实以代码、测试和文档为准，不确定先查证或询问。
- 配置键变更、i18n、文档与设置界面同一次改动同步：见 `.agent/rules/config-settings-sync.md` 与 `.claude/docs/architecture/config.md`。
- 提交前运行 `python3 scripts/check-docs.py`、`python3 scripts/check-overfitting.py` 与 `.agent/rules/verification-before-completion.md` 要求的最小验证集。

## 验证

完整命令表见 `AGENTS.md` → 验证命令；交付前必须实跑对应命令并给出退出码与证据级别，未实跑不得声称通过。
