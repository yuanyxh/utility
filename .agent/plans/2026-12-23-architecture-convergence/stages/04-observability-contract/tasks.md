# 阶段 4：全渠道可观测性契约 任务清单

- [x] T1 定义全渠道可观测性契约与旧契约对齐（依赖：无，规模：L）
- [x] T2 Server、LLM、锚点、调度与快照事件接入（依赖：T1，规模：M）
- [x] T3 代理事件与受控 trace 字段（依赖：T1，规模：L）
- [x] T4 质量、图、摘要错误日志与检索轨迹（依赖：T1，规模：L）
- [x] T5 Swift `[llm]` 对齐与 utility 契约同步校验（依赖：T1，规模：M）
- [x] T6 全渠道捕获、字段与隐私门禁测试（依赖：T2、T3、T4、T5，规模：M）
- [x] T7 阶段 review、文档与隔离 L3（依赖：T6，规模：M）

## 详细任务规格

以 `plan.md` 的 T1-T7 为准；每个任务包含文件、接口、验收、验证命令、依赖与步骤。

## 检查点 D（T1-T5）

- [x] gateway 契约导出含 `observability.json`，manifest 共 17 契约
- [x] 全渠道事件/隐私/追踪/错误词表定义完成，旧 logging 字段由单一来源派生或一致性校验通过
- [x] server/proxy/quality/graph/summarize/retrieval/Swift 发点接入，`schedule_run`/`llm_not_configured` 真实落盘
- [x] utility 17 契约校验、Swift 生成物与 `run-tests.sh` 通过

## 检查点 D2（T6-T7）

- [x] 逐事件捕获、隐私哨兵与失败用例测试通过
- [x] `code_review` 结论与修复记录写入 `plan.md` 验证记录
- [x] 隔离 L3 全渠道日志解析通过且无敏感内容泄漏
- [x] 双语文档契约数量与全渠道说明更新为 17 契约
