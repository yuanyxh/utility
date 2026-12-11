# 渲染抓取组件与 RSS 日报改版 任务清单

- [x] T1 渲染组件与 CLI（依赖：无，规模：M）
- [x] T2 宿主注入 render provider（依赖：T1，规模：S）
- [x] T3 gateway read_url render tier（依赖：T2，规模：M）
- [x] T4 ReadResult 补解（依赖：T3，规模：S）
- [x] T5 RSS 两阶段抓取与失败分类（依赖：T4，规模：L）
- [x] T6 日报新格式渲染与解析（依赖：T5，规模：L）
- [x] T7 l10n 键与生成（依赖：T6，规模：S）
- [x] T8 两仓死代码清理（依赖：T7，规模：M）
- [x] T9 测试与隔离验证（依赖：T8，规模：M）
- [x] T10 review、构建与隔离验证（依赖：T9，规模：M）

## 检查点 A（T1-T3）

- [x] `utility render` 对本地 JS 页输出 HTML
- [x] read_url 按 local→proxy→render 执行
- [x] 两仓构建通过

## 检查点 B（T4-T7）

- [x] RSS 识别 thin 并触发第二轮
- [x] 新格式 round-trip 通过
- [x] l10n 检查通过

## 检查点 C（T8-T10）

- [x] 死代码清理有调用方证据
- [x] 全套测试与隔离验证通过（L2）
