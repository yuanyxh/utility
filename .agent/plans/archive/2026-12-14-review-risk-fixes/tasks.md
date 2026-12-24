# 任务清单（2026-12-14 审查风险修复）

- [x] T1 fact 边写入保证端点实体（gateway）
- [x] T2 importance 来源标记（gateway）
- [x] T3 title 截断标注（gateway）
- [x] T4 RENDER_PROVIDER 契约导出（gateway）
- [x] T5 memory_expand 解析 point id（gateway）
- [x] T6 自检脚本 knowledge/日志根（Skill）
- [x] T7 假设清单更新（Skill）
- [x] T8 记忆图治理脚本与执行（数据）——生产 apply 完成：删除 64,904 悬空边、回填 11,968 节点，复测悬空 0，备份在废纸篓
- [x] T9 知识库残留移废纸篓（运行残留）——侧车/日志/Qdrant 旧集合已移；meta.json 已移除该集合，重启后不再重建
- [x] T10 全量验证、隔离端到端、code_review、部署与提交——1027 tests、ruff、swift build、e2e 通过；MCP 已重启并加载新代码；两仓已提交

检查点：C1 = T1-T5；C2 = T6-T9；C3 = T10。
