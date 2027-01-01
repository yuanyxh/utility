# Gateway 资源目录（生成物）

打包脚本 `scripts/package-utility.sh` 与 `make gateway` 把 `agent-gateway` 的
wheel、prompts 与 `contracts/*.json` 拷到这里，再由 `Package.swift` 的 `.copy("Gateway")` 带进 app。

- 目录内容不入库：`*.whl`、`prompts/` 已加入 `.gitignore`
- 契约副本入库并必须与 gateway 字节一致：固定 19 个（manifest 列出，含 `observability.json`、`storage.json` 与 `maintenance.json`）；`scripts/check-contracts.py` 覆盖现有消费端契约校验，`scripts/gen-contracts.py --check` 校验 8 个生成器
- 开发期不填充也可：`GatewayResources` 会回退到同级 `../agent-gateway/src/agent_gateway`
- 运行时路径唯一入口：`Sources/Core/GatewayResources.swift`
