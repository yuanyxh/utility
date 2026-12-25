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

## 第二轮修复（遗留关闭）

| 发现 | 修复 |
| --- | --- |
| 冷层 scope 迁移 `--limit` 无法续跑 | `migrate_collection` 支持 `cursor`、返回 `next_cursor`/`done`，`migrate_cold_scope.py` 新增 `--cursor`；回归测试覆盖两段续跑 |
| `_rewrite_graph` 覆盖跨 scope/其他 scope 边 | 仅更新 `cross_scope=0` 且原 scope 为空或相同 scope 的边；回归测试验证三类边归属 |
| `/api/llm/chat` 与 snapshot API 契约字段缺失 | 契约补 `profile`/`provider`、`scope_ids`/`full_tenant` 请求字段及 manifest `tenant_id`/`scope_ids` 响应字段，重导 `api.json` 并同步两仓 |
| 自定义 JWT `tenantClaim` 与缺 token 错误码 | 未验签 claim 值候选兜底解析任意 claim 名；JWT 部署无 Bearer 且无法解析租户时返回 `401 unauthorized`；回归测试 |
| `/mesh/*` 在 `MembershipResolver` 下缺 `user_id` | 非认证 mesh 分支走 `base_context` 解析租户；回归测试 |
| graph refresh Timer 线程未绑定租户上下文 | `_run_refresh` 绑定传入 `TenantContext`，Timer 线程读取租户 `graph.stateDir`；回归测试 |
| 生产 recall 未消费项目 `memory.retrievalMode` | recall 新增 `project_path`/`project_id`，经注册表解析后传递项目配置给 `resolve_retrieval_mode`，显式模式仍优先、未登记路径返回 `project_path_denied`；schema/文案/契约同步并有回归测试 |
| utility `graph.stateDir`/glob/容错/摘要脱敏 | `ScannerConfig` 按 `GATEWAY_PROJECT_DIR` → gateway `graph.stateDir` → `.agent-gateway` 解析状态目录并供 `FileWatcher` 排除；glob 支持 `!`/尾 `/`/字符类/转义；非字符串语言项忽略；`projectSummary` 控制字符收敛、截断并丢弃邮箱与疑似密钥值；回归测试 4 例 |

## 未执行项（如实保留）

- 真实企业网关 JWKS/真实 LLM 上游联调、真实 utility app 长期 smoke 未在本地环境执行；VM 使用合成 JWKS/本地 stub 完成端到端。

## 修复后验证

- gateway：ruff format/check、mypy 510 files、`--check-contracts`、`--check-config-schema`、overfitting 661 files 0、全量 `Ran 2026 tests OK (skipped=1)`。
- utility：`swift build`、`run-tests.sh`（334 tests）、`e2e-settings.sh`、契约 17 项、8 生成器、`check-doc-contracts.py`、overfitting 0 通过。
- VM `utility-env`：`scripts/e2e_multitenant_scope.py --isolated` 输出 `E2E_MULTITENANT_OK`，`role_processes.ok=true`、`cross_tenant_rejected=true`、`logging.no_secret/no_body=true`、`cleanup.temp_exists=false`，临时目录移入废纸篓，VM 已停止。VM 定向测试 71/72 通过，唯一失败为 `test_edge_import_has_no_disk_side_effects` 子进程仅保留 `src` 的 `PYTHONPATH` 而 VM 将 uvicorn 放在 `stage0-deps` 的环境差异，宿主 `.venv` 同用例通过。
