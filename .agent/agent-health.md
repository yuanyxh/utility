# Agent Health

## 2026-11-08

- Baseline created by the 1.5.0 upgrade; no steward run yet.
- Next check: 2026-11-15.
- Maintenance mode: hook.
- Scope checked: prompts, rules, skills, memory, hooks, MCP, subagents, commands, plugins, environment.

## 2026-11-20

- First full steward run; report age at start 12 days (threshold 7).
- Snapshot: macOS 27.2.1, Swift 6.4.2, master dirty (`VERSION`, `.agent/sandbox.md`).
- Applied: memory INDEX corrections (seed 1.5.0, `.agent-gateway/graph.sqlite`, notice removal), backlog todo-001 archived, AGENTS skill index adds sandbox/steward, environment re-probed.
- Open findings: `yunxiao` MCP Authorization is a literal token in `~/.claude.json` (user chose not to change); `status.md` six stale in-progress bullets archived same day (todo-20261120-001).
- Passing: budgets 118/200, core 13/60, rules <=113/120; hook registered and executable; 7 unique skills; all verification entrypoints resolve; no secrets in repo assets.
- Next check: 2026-11-27.

## 2026-12-02

- 第三次完整 steward 运行；开始时报告年龄 12 天（阈值 7），与 SessionStart 钩子提示一致。
- 快照：macOS 27.2.0、Swift 6.4.2、Node v24.16.0、Python 3.9.6、master 干净（`65f9aed`，1.2.59 已推送）。
- 通过：契约 `.claude/CLAUDE.md` 183/200 行（余量 17）；规则单文件最大 113/120；7 个技能，描述 61–131 字符、名称无重复；规则与技能索引 7/7 覆盖；8 个验证脚本与 agent-vibe 校验脚本、`entries.json` 全部可达；钩子 `agent-maintenance.sh` 存在、可执行、SessionStart 已注册；工作区密钥扫描 0 命中；无 `.bak`/`.tmp`/`.orig`/`.rej`；`review_by` 未过期（2027-05-23）；记忆 INDEX 13 条数据行无重复首列。
- 断引用：`.claude/CLAUDE.md:180` 的 `Sources/MCPScripts` 为「已于 2026-10-26 删除」的历史说明，非活引用；`.agent/plans/2026-11-20-workspace-terminal-only/plan.md` 引用的 `2026-11-19-workspace-markdown-workbench/plan.md` 不存在（既有断引用，未修）。
- 未关闭发现：`yunxiao` MCP Authorization 仍是 `~/.claude.json` 明文 token（自 2026-11-20 沿用，用户决定暂不处理）；`status.md` 当前目标仍写 1.2.48（2026-11-27），实际生产 1.2.59（12-02 部署）；计划目录双写 `.agent/plans`（17 项）与 `.claude/plans`（9 项），AGENTS.md 只规定前者；`.agent/knowledge/README.md` 未索引 `interaction-observability.md`；`environment.md` 最后更新 11-25，未覆盖 1.2.42→1.2.59 部署与 project_notes 下线。
- 已应用（用户确认四项）：`status.md` 目标重写为 1.2.59 并归档已完成项；`.claude/plans` 9 个文件迁入 `.agent/plans/legacy/`、5 处引用同步、旧目录移入废纸篓；`knowledge/README.md` 补 `interaction-observability.md`；`environment.md` 补 Node/Python、运行中实例与 `project_notes` 下线。yunxiao 明文 token 维持用户决定，留在 backlog `todo-20261202-005`。
- Next check: 2026-12-09。
