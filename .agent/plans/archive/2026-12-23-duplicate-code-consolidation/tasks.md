# 两仓重复代码收敛任务清单

- [x] T1 配置默认值单一来源（依赖：无，规模：M）
- [x] T2 图解析器公共 tree-sitter helper（依赖：无，规模：M）
- [x] T3 SQLite 备份 helper 统一（依赖：无，规模：L）
- [x] T4 快照导出重复客户端初始化与 manifest 写盘（依赖：无，规模：S）
- [x] T5 实体 reopen 元数据 helper 合并（依赖：无，规模：S）
- [x] T6 MCP 工具参数别名与热层守卫（依赖：无，规模：M）
- [x] T7 契约字段从 conventions 引用（依赖：T1，规模：M）
- [x] T8 Swift 配置合并与文件/占位符工具收敛（依赖：无，规模：M）
- [x] T9 LLM 同步/异步重试循环收敛（依赖：T7，规模：M）
- [x] T10 脚本层骨架收敛（增强档，依赖：T7/T8/T9，规模：M）

## 检查点 A（T1-T6）

- [x] gateway 定向与全量 unittest 通过
- [x] `--check-contracts`、`--check-config-schema`、mypy、ruff 通过
- [x] 默认值、解析输出、备份命名与快照行为无变化

## 检查点 B（T7-T9）

- [x] 契约 JSON 与 `Sources/Gateway/*.json` 无 diff
- [x] `swift build`、`swift test`、`bash scripts/run-tests.sh` 通过
- [x] LLM 稳定性测试覆盖超时、重试、未配置路径

## 增强档（T10）

- [x] utility 契约生成/检查脚本入口收敛
- [x] gateway 运维脚本 JSON-RPC 调用收敛
- [x] 两仓全量验证通过
