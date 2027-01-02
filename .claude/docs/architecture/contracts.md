# 跨仓契约与协议（宿主消费端）

本文说明 utility 如何消费 agent-gateway 契约，以及修改协议相关代码时的同步与校验要求。所有契约与全局协议由 agent-gateway 定义并导出，utility 只消费、适配和校验自身副本。

## 所有权与边界

- 协议权威源是 agent-gateway 仓的 `contracts/*.json`，固定 19 个并写入 `manifest.json`：`env`、`entries`、`graph`、`data`、`prompts`、`conventions`、`config`、`api`、`tools`、`graph-protocol`、`runtime`、`memory`、`proxy`、`quality`、`summarize`、`mesh`、`observability`、`storage`、`maintenance`。
- 本仓 `Sources/Gateway/*.json` 是 byte-for-byte 副本，`Sources/Gateway/README.md` 说明来源与拷贝流程；生成物与副本禁止手改。
- 契约字段、错误码、枚举、服务名、端点、默认值与文件名常量由 gateway 定义；本仓不反向修改契约。需要变更时先在 gateway 仓登记并导出，再同步副本、重新生成 Swift 常量并跑校验。
- 阶段 3 新增契约面：`config.json` 的 `projects` 键与 provider `aliases` 字段，`tools.json` 的 `project_lookup`/`project_impact` `project_id` 参数；宿主同步后运行 `gen-config-schema.py`、`gen-contracts.py --check` 与 `check-contracts.py`。
- 多租户加固新增契约面：`api.json` 的 `authentication`（`local`/`jwt`、JWT claims `tenant_id`/`sub`/`agent_id`/`scope_ids`/`writable_scope_ids`/`active_scope_id`、成员配置）与 `POST /api/memories/promote`、`POST /api/memory/network/promote` 路由；`conventions.json` 的 `scope_forbidden`(403)、`rate_limited`(429) 与租户项目状态路径 `<tenant_root>/projects/<sha256(realpath(project_root))[:16]>/`；`graph-protocol.json` 的只读项目声明配置 `<project_root>/.agent-gateway/config.json`、`state_dir`（`tenant_default`/`resolution_order`/相对路径解析）与 `refresh_lock`；`memory.json` 的 schema v14（`memory_schema_version`/`schema_version_of_sqlite`，v14 移除 `anchors`/`entity_aliases` 遗留 `scope` 列并新增 v14 迁移项）；`observability.json` 的 graph 渠道租户路径与认证/迁移事件；`config.json` 的 `server.auth.jwt.jwksTtlSeconds`/`jwksMaxStaleSeconds`/`jwksMinRefreshSeconds`/`jwksFetchTimeoutSeconds`；`tools.json` 的 `project_id`/`project_path` 参数；宿主同步后运行 `gen-contracts.py --check`、`check-contracts.py` 与 `check-doc-contracts.py`。
- gateway 源码、测试与 CI 不读取本仓文件、配置或脚本；本仓脚本只负责消费者校验。

## 契约与生成物

| 契约 | 本仓生成物 / 消费点 | 校验 |
| --- | --- | --- |
| `env.json` | `Sources/MCP/PythonScriptRunner.swift`、`Constants.swift` | `contract_checks.check_env` |
| `entries.json` | `Constants.swift` 的 `GatewayEntry` | `contract_checks.check_entries` |
| `graph.json` | `Sources/Scanner/Graph/GraphProtocol.swift` | `contract_checks.check_graph` |
| `data.json` | `Sources/Core/GatewayDomainContracts.swift` 的 `GatewayDataContract`、`ArchiveScope.swift` | `scripts/check-data-contract.py` |
| `prompts.json` | `PromptCatalog.swift`、资源副本 | `scripts/check-prompts-contract.py` |
| `conventions.json` | `Sources/Core/ProtocolConventions.swift` | `scripts/gen-conventions.py` |
| `config.json` | `Sources/Core/GatewayConfigSchema.swift` | `scripts/gen-config-schema.py` |
| `api.json` | REST 调用方与路径常量 | `scripts/check-api-paths.py` |
| `tools.json` | `Sources/Core/GatewayToolCatalog.swift` | `scripts/gen-tool-catalog.py` |
| `graph-protocol.json` | `Sources/Core/GatewayGraphProtocol.swift` | `scripts/gen-graph-protocol.py` |
| `runtime.json` | `Sources/Core/GatewayRuntimeContract.swift` | `scripts/gen-runtime-contract.py` |
| `memory.json` | `Sources/Core/GatewayMemoryContract.swift` | `scripts/gen-memory-contract.py` |
| `proxy.json`、`quality.json`、`summarize.json`、`mesh.json` | `Sources/Core/GatewayDomainContracts.swift` 的域常量 | `scripts/gen-domain-contracts.py` |
| `observability.json` | `Sources/Core/LLMCallPolicy.swift`、`Sources/Core/OpenAIClient.swift` 的 `[llm]` JSON 事件与失败分类 | `contract_checks.check_observability`（渠道/事件/隐私策略、旧 logging 字段派生、摘要错误码、Swift `LLMCallLogEvent` 字段与 `LLMFailureKind` 枚举一致性） |

生成器统一入口是 `scripts/gen-contracts.py`，当前 8 个生成器（含 `gen-prompt-groups.py` 从 `group_metadata` 生成 `PromptGroups.generated.swift`）；`--check` 校验已生成文件与契约一致。`scripts/check-contracts.py` 覆盖现有消费端契约校验（第 18 个 `storage.json` 与第 19 个 `maintenance.json` 为消费端无直接校验的领域契约）；`scripts/check-doc-contracts.py` 校验受管文档中的提示词/分组/契约/生成器计数、schema 版本与渠道数。

## 修改协议时的同步清单

- 配置键：先在 gateway 更新 `config.json` 与读取点，再同步 `Sources/Gateway/config.json`，运行 `scripts/gen-config-schema.py`；本仓同一次改动同步 `default-config.yaml`、`ConfigTypes`、`SettingsCatalog`、设置表单、i18n 与文档契约，并跑 `run-tests.sh` 与 `e2e-settings.sh`。
- 路由、工具、错误码：gateway 导出 `api.json`、`tools.json`、`conventions.json` 后同步副本并重新生成对应 Swift 常量；调用方只引用生成常量，不手写字符串。
- 数据文件与记忆快照：gateway 更新 `data.json` / `memory.json` 后同步副本并运行 `gen-domain-contracts.py` / `gen-memory-contract.py`，宿主侧 `ArchiveScope`、`MemorySnapshotService`、`ConfigArchive` 只引用 `GatewayDataContract`、`GatewaySummarizeContract`、`GatewayMemoryContract` 常量，不写网关文件名；快照校验字段清单（embedder identity/store ids/collection/shard/top shard 必填字段/vector_config kinds）来自 `memory.json` 生成常量，生产调用带配置目录时经 `memorySnapshot validate` 做权威校验；新增归档文件必须同时更新 `check-data-contract.py` 的常量映射。
- 网关配置文件名与路径：唯一来源是 `config.json` 的 `config_file` / `env_file`，由 `gen-config-schema.py` 生成 `GatewayConfigSchema.configFile` 与 `GatewayConfigSchema.configEnv`；宿主统一经 `GatewayConfigWriter.fileName`、`GatewayConfigWriter.fileURL(in:)`、`GatewayConfigWriter.archivePath` 使用，不新增硬编码文件名。
- 契约结构：顶层必须保留 `contract_version: 1`；本仓 `GatewayResources.supportsContract` 对版本不符或文件缺失直接失败，不做兼容回退。契约副本与生成物不一致时先修 gateway 导出，不手改本仓副本。
- 模型与稀疏槽位事实：`contracts/memory.json` 与 `contracts/data.json` 保留 `minilm384`（`core/models.py` 的 `LEGACY_TAG`）及其模型目录，因为生产 Qdrant 集合名与契约目录依赖该 tag；`Qdrant/bm25` 由 `services/memory/hot.py` 用于 mem0 集合 `bm25` sparse slot 与企业共享 Qdrant 混合检索。
- 可观测性契约：`observability.json` 冻结 8 个渠道（`server`、`llm_client`、`token_proxy`、`quality`、`graph`、`summarize_error`、`retrieval_trace`、`swift_debug_llm`）的事件名、字段、受控 trace 字段、隐私与错误词表；`conventions/proxy/memory/quality/graph-protocol` 的 logging 字段由它派生，`token_proxy` 的 `first_request_body.body_debug`/`proxy_http_error_body.body`/`client_text_miss.sample` 与 `retrieval_trace` 的 `query/semantic_query/returned/lead/related` 仅内部保留、禁止进入 API/工具响应；Swift `LLMCallLogEvent` 输出 `msg/timestamp/label/kind/attempt/attempts/duration_ms` 及可选 `status/error/delay_ms/retryable`，保留 `[llm]` 标记。

## 校验入口

```bash
python3 scripts/check-contracts.py
python3 scripts/gen-contracts.py --check
python3 scripts/check-config-contract.py --generated <agent-gateway.yaml>
bash scripts/run-tests.sh
bash scripts/e2e-settings.sh
```

## 修改后的自检

1. 确认没有手改 `Sources/Gateway/*.json` 或 `Sources/Core/Gateway*Contract.swift`、`GatewayConfigSchema.swift` 等生成文件。
2. 确认新增的 gateway 文件名、错误码、端点、服务名没有以字符串字面量散落入业务代码，均引用契约生成的常量或契约校验入口。
3. 确认协议变更通过上述命令，且 gateway 仓自身的契约导出与测试通过后再进入提交检查。
