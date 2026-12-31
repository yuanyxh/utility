# 待办

## 事项

| 编号 | 事项 | 优先级与状态 | 来源与备注 |
| --- | --- | --- | --- |
| todo-20261225-001 | 将 `.agent/rule-constraints.md` 纯文本例外（ENG-06/ENG-07/ENG-09、verification-before-completion、code-language、completion-report、retrieval-no-fitted-thresholds）逐步转为程序化约束 | P2 待办 | 来源：2026-12-25 基座升级 1.12.0 引入规则约束登记；负责人：项目维护者，复核日期 2027-03-31 |
| todo-20261231-001 | 为互操作性规则 INT-01..INT-05 建立跨仓协议矩阵自动门并接入规则约束检查 | P2 待办 | 2026-12-31 用户要求互操作性入两仓规则；对应 `.agent/rule-constraints.md` 纯文本例外，复核日期 2027-03-31 |

## 规则

- 一行一个事项；编号稳定，不复用。
- 优先级：P0 阻塞发布或用户，P1 当前阶段，P2 后续阶段，P3 可选。
- 只放未排期或延后事项；当前任务步骤留在任务计划中。
- 一个事项只有一个归属；需要时链接计划，不复制其步骤。
- 完成或拒绝时更新状态，并把该行移入下方归档。

## 归档

| 编号 | 事项 | 结果 | 日期 |
| --- | --- | --- | --- |
| todo-20261103-003 | 为 SwiftPM 增加可执行的依赖版本扫描与审计入口 | 已完成：新增 `scripts/check-deps.py`（离线校验 / `--outdated` / `--audit`），profile `verify.outdated`/`verify.audit` 已接入 | 2026-12-24 |
| todo-20261103-002 | RSS 历史 430 条未知日期无法回溯来源日期 | 用户决定不处理 | 2026-12-24 |
| todo-20261202-005 | `yunxiao` MCP Authorization 为 `~/.claude.json` 明文 token | 用户决定不处理 | 2026-12-24 |
| todo-20261202-001 | `status.md` 当前目标停留在 1.2.48 | 已完成：目标改为 1.2.59 与 12-02 审查整改，Mesh 已完成项转入「最近完成」 | 2026-12-02 |
| todo-20261202-002 | 计划目录双写 | 已完成：9 个旧计划迁入 `.agent/plans/legacy/`，5 处引用同步，`.claude/plans` 已移除 | 2026-12-02 |
| todo-20261202-003 | knowledge 索引缺项 | 已完成：README 补 `interaction-observability.md` | 2026-12-02 |
| todo-20261202-004 | environment.md 未复核 | 已完成：补 Node/Python、运行中实例（1.2.59、9001、8613）与 project_notes 下线 | 2026-12-02 |
| todo-20261123-001 | 记忆图层镜像缺 `tags` / `confidence` | 已完成：`node_meta` 补两键 + 归一化，LinkTest 回归，920 tests | 2026-11-23 |
| todo-20261103-001 | 1.1.41 工作区改动按主题拆分提交 | 已完成：工作区改动已随 1.2.x 多轮提交 | 2026-11-20 |
| todo-20261120-001 | status.md 六段旧「进行中」归档 | 已完成：保留换机迁移与 GUI 化两项待 L3，其余转历史 | 2026-11-20 |
