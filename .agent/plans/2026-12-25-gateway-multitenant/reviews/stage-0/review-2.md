# 阶段 0 独立 Review 2（安全边界/契约/跨仓）与复核

日期：2026-12-25 UTC+8；范围：阶段 0 实现、配置契约、可观测性、两仓同步与测试口径。

## 发现与关闭情况

| # | 发现 | 修复 | 复核证据 |
| --- | --- | --- | --- |
| R2-1 | mesh 路由 `_authorized` 与 `remote_token_middleware` 在携带错误 token 时仍回退 loopback 放行；mesh 路径可能绕过身份边界 | 有 Authorization 头必须匹配配置 token，否则 401；仅无 Authorization 时允许 loopback + host allowlist 回退；补 `test_local_wrong_token_is_rejected` | `tests.test_mesh_api`（24 tests）通过 |
| R2-2 | JWKS 强制刷新限频未结合最近刷新时间；轮转时强刷丢失旧 key；缺少失败限频、响应大小上限、URL 校验与观测事件 | 强制刷新以 `max(_last_force_attempt,_last_attempt)` 限频 60s；失败 60s 节流；强刷合并旧 key 并按 `max_stale` 过期；响应/文件上限 1MiB；`jwksUrl` 必须 http(s)；发射 `jwks_refresh/fetch_failed/stale` 与指标年龄 | `JwksCacheTests` 全部通过；`test_ttl_and_rate_limited_unknown_kid`、`test_stale_fallback_and_expired_failure` 通过 |
| R2-3 | `EdgeApplication` 对同一请求重复 resolver/配置加载；`AuthConfigError(invalid_request)` 统一 401；`uvicorn` 信任代理头；非回环 JWT 被强制要求 mesh token | `authenticate_request_with_context` 单次返回 context+principal；错误状态按 code 区分；`proxy_headers=False`；非回环仅在 mesh 启用且缺 token 时启动失败；resolver contexts 提取统一校验 | `test_edge_server`、`test_auth_jwt`、`test_tenant_startup_security` 通过 |
| R2-4 | `project_config` 敏感键正则遗漏 `api_key/access_key/private_key/credentials`；嵌套未知字段丢失；`memory.scope` 未校验；缓存键缺少 ctime/inode 且写入后未失效；缺 `project_config_loaded` | 扩展正则；新增 `section_unknown` 写回保留；scope 经 `validate_scope_id` 校验失败回退默认；缓存键 `(mtime,ctime,size,ino)`，write 后 pop；成功加载发射事件 | `tests.test_project_config` 新增嵌套/敏感键/非法 scope/graph 优先用例通过 |
| R2-5 | 过滤语义：`allows` 在指定语言白名单时未知扩展仍放行；索引器早期校验无法处理显式 lang；Swift `ScannerConfig` 不热重载、graph/top-level 回退不一致 | `ProjectFilter` 拆分 `allows_path`/`allows_language`，未知扩展在语言白名单下拒绝；索引器先路径后语言；Swift 改为 stat 指纹热重载、`graph` 对象存在时优先、空语义与 Python 对齐（默认 includes / 显式空 excludes） | Python 项目过滤测试与 Swift `ScannerConfigTests` 通过（utility 326 tests） |
| R2-6 | 事件契约/指标/端点与计划不一致；`/health` 缺 `auth_mode`、`/api/runtime/status` 无 scope_id；配置 schema auth 键 owner 为 host 导致宿主设置面遗漏 | 全量事件登记+通道同步；`/metrics` 新指标；`/health` additive；status 支持 `scope_id` 与迁移剩余；`server.auth.*` owner 改为 `OWNER_GATEWAY` 并重导契约同步 utility | `--export-contracts`、`test_contracts_sync`、`test_observability_contract`、`check-contracts.py`（17 项）通过 |
| R2-7 | 文档未同步 v12/auth/项目配置/混合指标；迁移 CLI 与契约缺失说明 | 更新 gateway `README.md`/`README.zh.md`、`CLAUDE.md`、`docs/architecture.md`、`docs/operations.md`、`runtime_contracts.py`（project_config 契约） | 文档/契约检查与 `check-doc-contracts.py`（utility）通过 |

## 复核结论

阻塞与应修项全部关闭；复核命令：

- gateway：1885 tests OK、ruff format/check 0、mypy 0、`--check-contracts` 与 `--check-config-schema` 通过
- utility：`swift build`、`bash scripts/run-tests.sh`（326 tests + 动态门禁 + 过拟合 0 findings）通过；契约 17 项同步一致
- 隔离 VM：阶段 0 54 tests + mesh 24 tests OK，环境已清理（临时目录移入 VM 废纸篓，VM 已停止）
