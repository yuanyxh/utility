# 提示词模板可视化设置 任务清单

- [x] T1 gateway 提示词清单协议与分组元数据（依赖：无，规模：M）
- [x] T2 gateway 提示词缓存失效接口（依赖：无，规模：S）
- [x] T3 宿主 PromptCatalog 与 PromptManager 统一加载/覆盖（依赖：T1，规模：M）
- [x] T4 旧配置迁移并移除内联模板键（依赖：T3，规模：M）
- [x] T5 提示词模板分组可视化设置页（依赖：T2、T3、T4，规模：L；拆 5a 草稿与校验、5b 视图与保存接线）
- [x] T6 文档同步与双仓回归（依赖：T1-T5，规模：M）

## 检查点 A（T1-T2）

- [x] gateway 单测通过
- [x] `contracts/prompts.json` 与 prompts 目录双向一致

## 检查点 B（T3-T4）

- [x] `swift build` 与宿主单测通过
- [x] `check-prompts-contract.py` 通过；迁移测试覆盖正常/冲突/非法/幂等
- [x] `e2e-settings.sh` 通过

## 检查点 C（T5-T6）

- [x] 提示词设置页离屏渲染通过，25 个 item 分组齐全
- [x] 保存覆盖文件与 `/api/prompts/reload` 联调通过（L2）
- [x] 两仓文档同步，`check-overfitting.py` 通过
