# 2026-12-07 审查遗留整改 实施计划

**目标：** 关闭 2026-12-07 项目审查中 A/B/C/D 四批 P2/P3 项，代码、规则与记忆三处同批收敛。
**背景：** 审查结论为「有风险，无 P0；1 项 P1、15 项 P2」。用户已确认四批全做，并允许直接修改 utility、agent-gateway、agent-vibe 三仓。
**架构：** utility 侧改翻译面板目标应用捕获与重试判定、RSS 抓取结果状态；gateway 侧加 402 告警、promoted 口径字段、主题预算扣减、跳目录诊断；记忆与基座侧 supersede 冲突条目、补 seed 安全规则、扩检查器覆盖。
**技术栈：** Swift 5.9 + AppKit + XCTest；Python 3.12 + aiohttp + unittest；agent-vibe seed 1.6.1
**计划状态：** 待批准
**依据：** `~/Documents/selfdata/notes/Review/2026-12-07/README.md` 与 03/04/08/09/10/12/14/15/16 分域报告

## 非目标

- 不改检索排序阈值、rerank 候选数或任何拟合常量（`.claude/rules/retrieval-no-fitted-thresholds.md`）。
- 不实现 402 自动 provider 回退（用户 2026-12-07 明确选择「只告警」）。
- 不动 projects_review 采集器的成本、Qdrant、promoted 统计口径代码（E 批未选）。
- 不清理 285 条 RSS 未知日期存量、不改 MCP RSS 采样（需另行确认）。

## 全局约束

- 代码注释、日志、测试名一律英文；UI 文案走 `Sources/Resources/<lang>.json`。
- 删除操作改为移到废纸篓，禁止 `rm`。
- 未获明确允许不提交、不推送、不部署。
- Python 断言用仓库既有 `unittest` 与 `ruff`；Swift 用 `swift build` 与 `scripts/run-tests.sh`。

## 复杂度追踪

无。

## 假设

- 假设 A：`PanelManager` 通过 `PanelProtocol` 动态调用 `showPanel`，属 `project_impact` 未覆盖的 `dynamic_reference`；改签名会影响所有面板。若不成立，改为逐面板核对调用点。
- 假设 B：`embed_query` 的 LRU 已让 `expand_episodes` 的二次嵌入成为缓存命中（`server_embed.py:272-305`），故不实施报告建议的「复用 query vector」。若不成立（缓存被关闭），p95 归因结论需重算。
- 假设 C：agent-vibe 未被图索引覆盖（审查 14 域已记录），改动后只能靠 `verify-instantiation.sh` 与人工核对，不依赖 `project_lookup`。

## 取舍

| 决策 | 代价 | 什么证据会让我改主意 |
|---|---|---|
| 面板只在隐藏→可见时捕获目标应用 | 面板可见时切到别的 app 再按热键，粘贴仍回到首个应用 | 用户实测该场景高频，则改为「当前台不是 utility 时刷新」 |
| RSS 全失败才判失败，部分失败仅标注 | 部分失败（如 42/43）仍算成功 | 真实分布显示部分失败导致日报质量明显下降 |
| 402 只告警不回退 | 断流仍需人工充值 | 再次出现 402 且人工恢复超过 10 分钟 |
| `isPreservable` 收紧用结构判据 | 可能让更多短文本多一次 LLM 调用 | 真实样本中重试率明显上升 |

## 交付分档

| 阶段 | 范围 | 交付标准 |
|---|---|---|
| MVP | T1-T5 | utility 两批修复完成，`swift build` 与 `run-tests.sh` 通过 |
| 完整版 | T1-T12 | 四批全部完成，gateway unittest 与 ruff 通过，规则与记忆落库 |
| 增强 | 未列 | 402 自动回退、采集器口径、RSS 存量清理，不阻塞本次验收 |

## 存储与迁移

无数据库结构变更。记忆条目按 `supersedes` 软替换，旧行保留可追溯，无降级路径需求。

## 性能与资源预算

| 项 | 上限 | 超限行为 | 验收基线 |
|---|---|---|---|
| RSS 单 feed 失败重试 | 1 次，间隔 1 s | 记为失败并继续下一 feed | 43 feed 全失败场景总耗时 < 90 s |
| 402 告警去重窗口 | 60 s / provider | 窗口内重复 402 只记一次 | 连续两条 402 只产生 1 条 ERROR |

## 文件结构

| 文件 | 动作 | 职责 |
|---|---|---|
| `Sources/Translation/TranslationPanelController.swift` | 修改 | 目标应用只在隐藏→可见时捕获 |
| `Sources/Translation/TranslationRetryPolicy.swift` | 修改 | 空输出先判可保留；收紧代码/缩略语判据 |
| `Sources/Translation/Translator.swift` | 修改 | 两条重试路径统一到可注入函数 |
| `Sources/RSS/RSSManager.swift` | 修改 | 抓取结果结构化并单次重试 |
| `Sources/RSS/RSSDigestService.swift` | 修改 | 全失败抛错，部分失败标注 |
| `Sources/RSS/RSSCommand.swift` | 修改 | `--fetch` 适配新返回值 |
| `Sources/Core/MenuBarManager.swift` | 修改 | 菜单抓取适配新返回值 |
| `Tests/UtilityTests/TranslationPanelTargetTests.swift` | 新建 | 目标应用捕获策略 |
| `Tests/UtilityTests/TranslationRetryPolicyTests.swift` | 修改 | 新增反例 |
| `Tests/UtilityTests/TranslatorRetryTests.swift` | 新建 | 注入式重试路径 |
| `agent-gateway .../proxy/proxy_rewrite.py` | 修改 | 402 余额告警 |
| `agent-gateway .../retrieval/pipeline.py` | 修改 | promoted 口径字段 |
| `agent-gateway .../knowledge/knowledge_engine.py` | 修改 | 主题生成返回实际调用数 |
| `agent-gateway .../knowledge/knowledge_refill.py` | 修改 | 按实际调用扣预算 |
| `agent-gateway .../graph/analysis.py` | 修改 | 跳过目录诊断 |
| `agent-vibe/seeds/zh/rules/core/safety.md` | 修改 | SEC-05 / SEC-06 |
| `projects_review/scripts/check_agent_vibe.py` | 修改 | 覆盖 `.claude/rules` 行数 |

## 依赖图

```mermaid
flowchart TD
    T1 --> T2 --> T3
    T4 --> T5
    T6 --> T7 --> T8 --> T9
    T10 --> T11 --> T12
```

## 任务

任务明细与勾选项见 `tasks.md`，本节只保留索引。

| 编号 | 标题 | 仓 | 规模 |
|---|---|---|---|
| T1 | 翻译面板目标应用冻结 | utility | S |
| T2 | 重试判定顺序与可保留判据 | utility | S |
| T3 | Translator 重试路径统一并注入 | utility | M |
| T4 | RSS 抓取结果结构化 | utility | M |
| T5 | RSS 失败与无内容分离 | utility | M |
| T6 | 402 余额告警 | gateway | S |
| T7 | promoted 口径字段 | gateway | S |
| T8 | 主题生成预算按实扣减 | gateway | S |
| T9 | 跳过目录诊断 | gateway | S |
| T10 | supersede 冲突记忆 | 记忆库 | XS |
| T11 | seed 安全规则 | agent-vibe | S |
| T12 | 检查器覆盖 `.claude/rules` | projects_review | S |

## 检查点

- 检查点 A（T1-T3）：`swift build` 通过，`scripts/run-tests.sh` 全过，新增测试覆盖三条路径。
- 检查点 B（T4-T5）：`swift build` 与全量测试通过；用伪造全失败场景断言退出非 0。
- 检查点 C（T6-T9）：gateway `python -m unittest discover` 与 `ruff check` 通过。
- 检查点 D（T10-T12）：`recall` 能查到新记忆且旧条目标 superseded；`check_agent_vibe.py` 输出含 `.claude/rules` 超限项。

## 未覆盖输入类

| 输入或条件 | 期望行为 | 对应测试任务 |
|---|---|---|
| 空输入 / 纯空白 | 不重试、不抓取 | T2 |
| URL、代码、单缩略语 | 不重试 | T2 |
| 带括号的自然句 | 允许原样重试 | T2 |
| 全部 feed 失败 | 退出非 0，日报不写「无有效内容」 | T5 |
| 40/43 feed 失败 | 成功，日报标注失败数 | T5 |
| 同一 provider 连续 402 | 只记 1 条 ERROR | T6 |

## 风险与回滚

| 风险 | 影响 | 缓解 | 回滚 |
|---|---|---|---|
| 冻结目标应用牺牲重新选 app 场景 | 中 | 补测试锁定预期；用户 L3 手测 | 还原 `TranslationPanelController.swift:447` 的赋值并删守卫 |
| `isPreservable` 收紧导致重试增多 | 中 | 反例覆盖括号句与大写普通词 | 还原 `TranslationRetryPolicy.swift:26-42` |
| Translator 重构引入回归 | 中 | 回调与 async 两条路径共用同一函数并各写测试 | `git checkout -- Sources/Translation/Translator.swift` |
| RSS 全失败退出非 0 改变任务状态语义 | 中 | 仅全失败触发；部分失败仍 0 | 还原 `RSSDigestService.swift:32-35` 与退出判定 |
| seed 规则影响新项目 | 低 | 只新增两条，不改既有 ID | `git -C agent-vibe checkout -- seeds/zh/rules/core/safety.md` |
| 检查器扩展误报其他项目 | 低 | 输出为告警而非失败 | 还原 `check_agent_vibe.py` 行数检查段 |

## 开放问题

- 无。

## 批准记录

- 状态：待批准
- 批准人：
- 批准时间：
