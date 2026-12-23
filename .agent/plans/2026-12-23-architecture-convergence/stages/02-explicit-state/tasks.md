# 阶段 2：状态显式化 任务清单

- [ ] T1 实现 `AnchorSummaryRefreshRuntime`（依赖：无，规模：L，拆 T1a/T1b）
- [ ] T1a runtime 状态、去重 key、contextvar（依赖：无，规模：M）
- [ ] T1b daemon 线程执行、并发、停止与取消清理（依赖：T1a，规模：M）
- [ ] T2 接入 server/钩子并移除全局状态（依赖：T1，规模：M）
- [ ] T3 访问触发过滤与 `queue.skipped` 状态字段 + 契约同步（依赖：T1，规模：M）
- [ ] T4 生命周期、并发与多库隔离测试（依赖：T3，规模：M）
- [ ] T5 阶段 review、文档与隔离 L3（依赖：T4，规模：M）

## 详细任务规格

以 `plan.md` 的 T1-T5 为准；每个任务包含文件、接口、验收、验证命令、依赖与步骤。

## 检查点 B（T1-T4）

- [ ] gateway 全量测试、ruff、mypy、overfitting 通过
- [ ] 无模块级可变刷新状态
- [ ] 双库、取消、force、退避与未配置测试通过

## 检查点 B2（T5）

- [ ] `code_review` 结论与修复记录写入本节下方
- [ ] 隔离 L3 启停、刷新、状态接口、日志检查通过
- [ ] 退出耗时 ≤ 6s 已实测记录
