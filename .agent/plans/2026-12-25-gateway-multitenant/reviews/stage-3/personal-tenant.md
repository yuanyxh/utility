# 阶段 3 个人与租户隔离实测

## 个人本机 smoke

- 检查 `~/.config/agent-gateway/agent-gateway.yaml`：本机未生成该配置文件（`config_present=no`），未读取或修改任何生产数据。
- 隔离 HOME 下 `agent-gateway --check` 退出码 0（见 `run.md` 与 `vm-e2e.md`）。
- utility 设置回归：`bash scripts/e2e-settings.sh` 通过，`coverage: 125/125`、`roundtrip: ok`、`production config hashes unchanged`，覆盖默认配置、表单与 `agent-gateway.yaml` 校验。

## 租户项目隔离

- `tests/test_project_registry.py::test_cross_tenant_entries_are_invisible`：租户 A 注册表含租户 B 项目时，A 按 id 与路径均无法解析。
- `tests/bruteforce/test_stage3_project_llm.py::test_tenant_isolation_and_config_entries`：租户 `globex` 对租户 `acme` 的项目按路径与 id 均被 `project_path_denied` 拒绝。
- `tests/test_llm_routing.py` 与实跑脚本验证 profile 解析与项目配置按当前租户上下文生效；token-proxy 使用注册表校验项目根并返回空 profile 拒绝未登记根。
- 跨租户共享 Qdrant/记忆作用域隔离由阶段 2 证据覆盖，本阶段未改动该路径。

## 结论

个人路径无配置改动；租户项目边界、路径白名单与 LLM profile 路由在隔离环境与单元/暴力测试中通过。生产个人网关真实 LLM 调用未执行（避免触碰生产凭据），由本地 stub 实跑替代，列为未达 L3 项。
