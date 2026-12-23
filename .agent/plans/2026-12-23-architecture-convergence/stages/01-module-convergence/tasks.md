# 阶段 1：模块收敛 任务清单

- [ ] T1 基线与调用方清单（依赖：无，规模：S）
- [ ] T2 拆分 `anchors.py` 关系/召回/嵌入（依赖：T1，规模：M）
- [ ] T3 拆分 `anchor_summary.py` 存储/生成/刷新（依赖：T2，规模：M）
- [ ] T4 拆分 `server_memory.py` 工具 handler（依赖：T3，规模：M）
- [ ] T5 拆分 `server.py` REST handler 与应用装配（依赖：T3、T4，规模：M）
- [ ] T6 阶段 review 与修复（依赖：T5，规模：M）
- [ ] T7 阶段隔离 L3 smoke（依赖：T6，规模：S）

## 详细任务规格

以 `plan.md` 的 T1-T7 为准；每个任务包含文件、接口、验收、验证命令、依赖与步骤。

## 检查点 A（T1-T5）

- [ ] gateway 全量测试、ruff、mypy、overfitting 通过
- [ ] 拆分后模块无循环依赖，行数目标有记录
- [ ] 外部工具/REST 行为快照一致

## 检查点 B（T6-T7）

- [ ] `code_review` 结论与修复记录写入本节下方
- [ ] 隔离 L3 smoke 全部检查通过
- [ ] 临时环境清理完成
