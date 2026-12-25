# 多维度独立子代理 Review 与修复

## 审查分工

- 子代理 1：租户隔离、身份/作用域、记忆数据面（`55b624b..b29392d`）。
- 子代理 2：token-proxy、LLM profile、项目注册表、路径白名单与契约。
- 子代理 3：utility 客户端、跨仓契约与文档一致性。

## 已修复项

| 发现 | 修复 |
| --- | --- |
| 已注册 root 被替换为符号链接后越界 | `project_registry` 解析时校验 root 未被替换，`projects.json` 条目保留注册时路径；回归测试通过 |
| YAML 配置项写入 `projects.json` 造成撤销无效/旧配置遮蔽 | 注册只重写文件条目，读取时文件优先于配置；回归测试通过 |
| YAML provider `profile` 在序列化/契约丢失 | `config._providers_payload` 保留 profile，schema/proxy 契约与 utility `proxy.json` 同步 |
| token-proxy 非法 auth mode fail-open | `_auth_mode` 非法值抛 `AuthConfigError` 并返回 401 |
| token-proxy 未校验租户成员 | JWT 分支调用 `MembershipResolver.validate_principal` |
| 网关控制头转发到上游 | `proxy_rewrite` skip_headers 剥离 profile/project-root/scope/tenant/user 头 |
| 矛盾检测信任越界 `conflicting_id` | 仅接受 band 内候选 ID，冷热分支均校验 |
| maintenance 跨用户聚类/摘要合并 | `sample_relations` 仅同 scope 配对，`_merge_groups` 按 scope 分桶 |
| 维护上下文双 active scope | `_ActiveService` 以 tenant-wide filter 的 active scope 同步绑定 ScopeRef |
| 投影删除返回 False 仍确认 tombstone | `_process_job` 失败重试，`reconcile` 传递 row scope 且拒绝时计错 |
| 快照混合 scope 点通过校验 | 改为所有非空 scope 字段均须在允许集合内 |
| `purge_expired` 跨用户删除 activation | 无显式 filter 时绑定当前/上下文 filter，不删除不可见节点 activation |
| anchor recall 忽略 retrieval mode filter | 锚点线程绑定 `resolved_scope_filter` |
| `projects.json`/`projects.lock` 未入数据契约 | `DATA_FILES` 与 utility `ArchiveScope` 补录并重导契约 |
| utility v1/v2 与 glob/languages 不一致 | v1 忽略 v2 段、v2 才校验 scope；无斜杠 glob 匹配任意层级；语言裁剪空白 |
| provider profile 设置面缺失 | 表单、SettingsCatalog、双语 i18n、default-config 与生成访问器同步 |

## 尚未修复/待确认项（如实保留）

- 冷层 scope 迁移 `--limit` 续跑 cursor/`_rewrite_graph` 跨 scope 边归属。
- `/api/llm/chat` 与 snapshot API 契约新增字段未补导出；自定义 JWT tenantClaim 解析与 JWT 缺失 token 错误码仍不一致。
- `/mesh/*` 在 MembershipResolver 下缺 user_id 问题、graph refresh Timer 线程未绑定传入租户上下文。
- 项目配置 `memory.retrievalMode` 在生产 recall 调用链消费、`projectSummary` 字段校验/脱敏、`graph.stateDir` 项目目录解析一致性。
- 计划中“真实企业网关 JWKS/真实 LLM 上游联调、真实 utility app 长期 smoke”仍未执行。

## 修复后验证

- gateway：ruff format/check、mypy 510 files、`--check-contracts`、`--check-config-schema`、overfitting 661 files 0、全量 `Ran 2019 tests OK (skipped=1)`。
- utility：`swift build`、`run-tests.sh`、`e2e-settings.sh`、契约 17 项、8 生成器、overfitting 0 通过。
- VM `utility-env`：28 个定向测试 OK；`scripts/e2e_multitenant_scope.py --isolated` 在 VM 输出 `E2E_MULTITENANT_OK`（含真实角色进程 JWT 双租户两用户、跨租户拒绝、项目白名单、LLM profile、v11 迁移、日志脱敏与清理），临时目录移入废纸篓，VM 已停止。
