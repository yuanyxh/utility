# 阶段 3 审查 2（安全、契约与跨仓一致性）

声明：本环境未启用独立多 agent 审查，本轮为当前会话按安全/契约/宿主维度单遍自查，存在确认偏差。

## 范围

- 契约：`contracts/{config,tools,observability}.json` 与 utility `Sources/Gateway/*.json`、`GatewayConfigSchema.swift`、`GatewayToolCatalog.swift`、`GatewayObservabilityContract.swift`。
- 安全：路径白名单、注册表损坏隔离、凭据脱敏、proxy profile 路由与项目根校验。
- 文档：两仓 README/CLAUDE/架构与运维迁移回滚说明。

## 核对结果

- 契约逐字节同步，gateway `--check-contracts`/`--check-config-schema` 与 utility `gen-contracts.py --check`、`check-contracts.py` 均通过。
- `project_path_denied` 日志不含路径正文，`llm_profile_resolved` 不含密钥与 endpoint；`apiKeyEnv` 优先于内联 key，项目文件敏感键被拒绝。
- 未登记项目根不会被 proxy 读取项目配置；跨租户注册条目被过滤；损坏注册表移动到 `~/.Trash` 后拒绝请求。
- 文档补充阶段 3 配置键、项目注册表、LLM profile、多租户部署与迁移/回滚步骤。
- 发现并修正：阶段 2 报告 `reviews/stage-2/bruteforce.md` 含个人绝对路径触发 overfitting P0，已改为 `<repo-root>` 相对占位；复跑 overfitting 0 findings。
- 发现 MCP 项目图索引未包含新建文件，重建后 `project_impact` 可查到阶段 3 符号，已记录于 `impact.md`。

## 结论

无阻断或应修项；证据级别：契约与脱敏为 L2（测试/命令），VM 隔离为 L3（VM 测试），生产个人真实 LLM 调用未执行（未达 L3）。
