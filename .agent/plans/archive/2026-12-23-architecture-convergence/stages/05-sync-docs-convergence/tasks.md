# 阶段 5：跨仓同步与文档收敛 任务清单

- [x] T1 分组元数据单一来源与 Swift 生成（依赖：无，规模：M）
- [x] T2 文档计数与 schema 版本门禁（依赖：T1，规模：M）
- [x] T3 `CLAUDE.md` 与架构文档去重（依赖：T1，规模：M）
- [x] T4 双仓同步清单与最终全量门禁（依赖：T2、T3，规模：M）
- [x] T5 阶段 review 与隔离 L3 全链路回归（依赖：T4，规模：M）

## 详细任务规格

以 `plan.md` 的 T1-T5 为准；每个任务包含文件、接口、验收、验证命令、依赖与步骤。

## 检查点 E（T1-T4）

- [x] `prompts.json` 含 `group_metadata` 且 Swift 分组由生成器产出
- [x] `check-doc-contracts.py` 与双仓全量门禁通过
- [x] `CLAUDE.md` ≤160 行且 `docs-map.md` 完整

## 检查点 E2（T5）

- [x] `code_review` 结论与修复记录写入本节下方
- [x] 隔离 L3 全链路回归通过
- [x] 生产配置与数据未变化

## 检查点 E 记录

- `prompts.json` 含 6 组 `group_metadata`；`PromptCatalog.knownGroups` 来自 `PromptGroupsGenerated.groups`；`gen-contracts.py --check` 8/8。
- `check-doc-contracts.py` 23 files / 6 checks / 26.1 ms；双仓全量门禁通过（gateway 1660 tests、utility 267 tests 9/9）。
- `.claude/CLAUDE.md` 139 行；`docs-map.md` 经定向复核确认无未处理条目。

## 检查点 E2 记录

- 独立 review 首轮：1 阻断 + 1 应修 + 3 建议，全部修复；定向复核结论“所有发现已关闭，可合并”。
- 隔离 L3：阶段 3/4/5 三脚本顺序通过，总计 7.95s；包含 v9→v10 迁移与 pre-v10 备份、关联画像、摘要缓存/刷新、工具调用、状态接口、日志契约解析、优雅退出；生产配置与数据未变化。
