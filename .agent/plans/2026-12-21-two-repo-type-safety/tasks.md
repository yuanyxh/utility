# 两仓静态类型边界与动态字典收敛任务清单

执行前先核对 [plan.md](plan.md) 与两仓工作树；本清单记录任务与执行结果，任务已全部完成。文件路径中 `G/` 为 agent-gateway 仓根，`U/` 为 utility 仓根。

## 任务索引

- [x] G0 Python 类型门禁与共享 `JsonValue`（依赖：无，规模：M）
- [x] G1 核心配置类型层（依赖：G0，规模：M）
- [x] G2 记忆快照与归档清单类型化（依赖：G0、G1，规模：M）
- [x] G3 Mesh/Proxy 边界类型化（依赖：G0、G1，规模：M）
- [x] G4 剩余热点解析与 mypy 收口（依赖：G2、G3，规模：M）
- [x] U0 Swift 动态访问基线门禁与 `ConfigValue`（依赖：无，规模：M）
- [x] U1 配置读写、未知键保留与设置 roundtrip 类型化（依赖：U0，规模：M）
- [x] U2 快照与归档 manifest `Codable` 化（依赖：U0、U1，规模：M）
- [x] U3 Mesh/SSE/错误信封 DTO 化（依赖：U0、U1，规模：M）
- [x] U4 MCP 链路 DTO 化（依赖：U0、U1，规模：M）
- [x] U5 RSS/渲染/设置探测类型化（依赖：U0、U1，规模：M）
- [x] U6 剩余 CLI/Graph 与契约/环境测试动态访问清零（依赖：U2-U5，规模：M）
- [x] U8 设置项、配置/工作区命令与旧提示词迁移动态访问清零（依赖：U0、U1，规模：M）
- [x] U9 面板/平台协议、资源定位与本地化动态访问清零（依赖：U0、U1，规模：M）
- [x] U7 门禁与文档固化（依赖：G4、U6、U8、U9，规模：S）

## 检查点

### 检查点 A（G0、U0 后）

- [x] `G` 的 mypy 配置与 `JsonValue` 测试通过，现有 gateway 测试不回归
- [x] `U` 的 `check-dynamic-access.py` 基线可复现，未登记新增动态访问会失败
- [x] 两仓各自 `git diff` 仅包含本检查点任务文件

### 检查点 B（G1、U1 后）

- [x] `G` 配置相关测试与 `--check-contracts`、`--check-config-schema` 通过
- [x] `U` `swift build`、`bash scripts/run-tests.sh`、`bash scripts/e2e-settings.sh` 通过
- [x] `GatewayConfigWriter` 与 `ConfigManager` 不再使用 `[String: Any]` 保存业务配置

### 检查点 C（G2、U2 后）

- [x] `G` 快照导出/校验/恢复/续跑测试通过
- [x] `U` 快照校验、归档导出/导入/回滚测试通过
- [x] 两仓 manifest 字段集合与错误分类保持现状

### 检查点 D（G3、G4、U3-U6、U8、U9 后）

- [x] 两仓协议与解析回归通过
- [x] 全仓 `Sources/` 与 `Tests/` 的 `[String: Any]`、`JSONSerialization` 白名单仅剩生成文件或已批准单一边界
- [x] `G` mypy 目标模块及其对应测试列表通过

### 检查点 E（U7 后）

- [x] 两仓完整验证命令通过
- [x] 新门禁纳入现有测试入口与文档，扫描覆盖 `Sources/` 与 `Tests/`
- [x] 无未登记动态访问（含测试文件），无提交动作

## G0：Python 类型门禁与共享 `JsonValue`

**文件**

- 新建：`G/src/agent_gateway/core/types.py`
- 修改：`G/pyproject.toml`（`dev` 依赖与 `[tool.mypy]` 配置）
- 测试：新建 `G/tests/test_typed_boundaries.py`

**接口**

- 消费：标准库 `typing`/`collections.abc`，无 `services` 依赖。
- 产出：
  - `JsonValue = None | bool | int | float | str | list["JsonValue"] | dict[str, "JsonValue"]`
  - `class BoundaryError(ValueError)`
  - `require_object(value: object, where: str) -> dict[str, JsonValue]`
  - `optional_object(value: object, where: str) -> dict[str, JsonValue] | None`
  - `require_string(value: object, where: str) -> str`
  - `require_bool(value: object, where: str) -> bool`
  - `require_int(value: object, where: str) -> int`
  - `require_number(value: object, where: str) -> float`
  - `require_string_list(value: object, where: str) -> list[str]`

**验收**

- [x] 边界辅助函数对对象、列表、标量、null 与非法类型返回明确错误，错误包含 `where` 与字段名。
- [x] `core` 不 import `services`，`ruff check` 与 `ruff format --check` 通过。
- [x] `pyproject.toml` 中 mypy 配置只对目标模块及其对应测试文件启用严格选项，首次启用不引入全仓错误。

**验证**

- 命令：`cd G && PYTHONPATH=src .venv/bin/python -m unittest tests.test_typed_boundaries -v`
- 命令：`.venv/bin/ruff check src tests scripts && .venv/bin/ruff format --check src tests scripts`
- 期望：测试通过，ruff 通过；安装 dev 依赖后 mypy 目标模块 `Success: no issues found`。

**依赖 / 规模**：无 / M

- [x] 先写 `test_typed_boundaries.py`，覆盖对象/列表/标量/null/错误路径。
- [x] 运行测试确认因 `core.types` 不存在失败。
- [x] 实现 `core/types.py` 与 `BoundaryError`。
- [x] 更新 `pyproject.toml` 的 `dev` 依赖与 mypy 目标模块（含对应测试）配置。
- [x] 运行验证命令并记录输出。

## G1：核心配置类型层

**文件**

- 修改：`G/src/agent_gateway/core/config_loader.py`
- 修改：`G/src/agent_gateway/core/config.py:41-169`
- 修改：`G/src/agent_gateway/core/config_schema.py`
- 测试：`G/tests/test_config_unified.py`、`G/tests/test_config_contract.py`

**接口**

- 消费：`core.types` 的 `JsonValue` 与 `require_*`/`optional_object`。
- 产出：
  - `config_loader.load_document(path: Path) -> dict[str, JsonValue]`
  - `config_loader.value(path: str, default: JsonValue | None = None) -> JsonValue | None`
  - `config.py` 的 `raw(path: str, default: JsonValue | None = None) -> JsonValue | None`
  - `config.py` 的 `yaml_value(path: str, default: T) -> T`（bool/int/float/str/list 类型重载）
  - `_serialize(node: JsonValue, kind: str) -> str`

**验收**

- [x] 现有 env → YAML → default 优先级、空值/列表/对象判断和 `_YAML_FALLBACKS` 行为不变。
- [x] `core/config_loader.py` 与 `core/config.py` 不再用未类型化 `dict`/`Any` 解析配置节点；非法节点抛 `BoundaryError` 并带路径。
- [x] `--check-config-schema` 与 `--check-contracts` 输出无差异。

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_config_unified tests.test_config_contract -v`
- 命令：`PYTHONPATH=src .venv/bin/python -m agent_gateway.cli.minod --check-config-schema && PYTHONPATH=src .venv/bin/python -m agent_gateway.cli.minod --check-contracts`
- 期望：测试通过，契约无差异。

**依赖 / 规模**：G0 / M

- [x] 补配置合法值、非法值、空值与缺失路径测试。
- [x] 修改 `config_loader.py` 暴露类型化文档/value。
- [x] 修改 `config.py` accessor 使用 `JsonValue` 与显式类型转换。
- [x] 将 `config_schema.py` 的静态键描述收敛为类型化结构并保持导出一致。
- [x] 运行验证命令。

## G2：记忆快照与归档清单类型化

**文件**

- 修改：`G/src/agent_gateway/services/memory/snapshot.py:321-480`
- 修改：`G/src/agent_gateway/cli/memory_contract.py`（如需保持 manifest 字段导出一致）
- 测试：`G/tests/test_memory_snapshot.py`

**接口**

- 消费：`core.types` 的 `JsonValue`、`require_*`。
- 产出：
  - `SnapshotEmbedder`、`SnapshotShard`、`SnapshotCollection`、`SnapshotCursor`、`SnapshotManifest` dataclass
  - `SnapshotManifest.from_mapping(mapping: Mapping[str, JsonValue]) -> SnapshotManifest`
  - `SnapshotManifest.to_mapping() -> dict[str, JsonValue]`
  - `MANIFEST_REQUIRED_FIELDS`、`COLLECTION_REQUIRED_FIELDS`、`SHARD_REQUIRED_FIELDS` 保持既有导出字段顺序与内容

**验收**

- [x] manifest 缺失字段、类型错误、点数/分片数不一致、重复 collection、非法相对路径继续返回既有 `SnapshotError` 错误码和消息分类。
- [x] 快照导出、续跑、恢复、失败重导、回滚与 U+2028/U+2029 测试全部通过。
- [x] `contracts/memory.json` 与 `contracts/data.json` 不因任务产生字段变化。

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_memory_snapshot -v`
- 命令：`PYTHONPATH=src .venv/bin/python -m agent_gateway.cli.minod --check-contracts`
- 期望：快照测试通过，契约无差异。

**依赖 / 规模**：G0、G1 / M

- [x] 先为 manifest 边界构造/损坏用例补测试。
- [x] 定义 dataclass 与 `from_mapping`/`to_mapping`。
- [x] 替换 `_check_manifest_*`、`_load_manifest` 与导出路径中的字典逐字段访问。
- [x] 运行验证命令。

## G3：Mesh/Proxy 边界类型化

**文件**

- 修改：`G/src/agent_gateway/services/proxy/proxy_client.py`
- 修改：`G/src/agent_gateway/services/mesh/models.py`
- 修改：`G/src/agent_gateway/services/mesh/api.py`
- 修改：`G/src/agent_gateway/core/config.py`（clientAccel/clientText payload 解析出口）
- 测试：`G/tests/test_config_unified.py`、`G/tests/test_mesh_*.py`（执行时以现有 mesh 测试文件名为准）

**接口**

- 产出：
  - `ClientAccel.from_mapping(value: object) -> ClientAccel`
  - `ClientText.from_mapping(value: object) -> ClientText`
  - mesh 请求/响应只通过 `services/mesh/models.py` 类型化模型进入 handler，不再直接读原始 `dict`

**验收**

- [x] `replaceDefaults` / `replace_defaults` 映射、默认值 false 与非法配置行为不变。
- [x] Mesh 注册、心跳、注销、发送、列表接口的现有测试全部通过；错误码原样保留。
- [x] 不改变 `server.proxy.clientAccel`/`clientText` 配置结构与 `contracts/config.json`。

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_config_unified -v`，随后运行 mesh 相关测试文件
- 命令：`PYTHONPATH=src .venv/bin/python -m agent_gateway.cli.minod --check-contracts`
- 期望：配置与 mesh 测试通过，契约无差异。

**依赖 / 规模**：G0、G1 / M

- [x] 补充 clientAccel/clientText 合法/非法映射测试。
- [x] 为 `ClientAccel`/`ClientText` 增加 `from_mapping` 并移除松散的 payload dict 解析。
- [x] 核对 `services/mesh/models.py` 字段与 `contracts/mesh.json` 一致，收紧 api handler 入参类型。
- [x] 运行验证命令。

## G4：剩余热点解析与 mypy 收口

**文件**

- 修改：`G/src/agent_gateway/llm/client.py`
- 修改：`G/src/agent_gateway/services/retrieval/tuning.py`
- 修改：`G/src/agent_gateway/services/quality/engines.py`（按实际文件目录调整）
- 修改：`G/src/agent_gateway/services/fetch/http.py`
- 修改：`G/pyproject.toml`（扩大严格 mypy 模块列表，含对应测试）
- 测试：对应 `tests/test_llm_*`、`tests/test_quality_*`、`tests/test_retrieval_*`、`tests/test_fetch_*` 现有测试，动态 dict/`Any` 断言改为类型化模型或 `JsonValue` 边界

**接口**

- 消费：`core.types`、现有配置 accessor 与协议模型。
- 产出：LLM 响应/质量评分 JSON 通过 dataclass/Pydantic 或 TypedDict 边界解析；检索调参来自类型化配置树；测试使用上述类型化模型构造与断言。

**验收**

- [x] 目标模块及其对应测试在 mypy 严格配置下无错误，且新增模块列表只增不减。
- [x] 模型响应缺字段、错误 JSON、截断/降级路径保持现有错误分类与重试行为；对应测试动态 dict/`Any` 断言清零且断言与改造前等价。
- [x] gateway 完整测试、ruff、`check_overfitting.py`、`--check-contracts`、`--check-config-schema` 全通过。

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t .`
- 命令：`.venv/bin/ruff format --check src tests scripts && .venv/bin/ruff check src tests scripts`
- 命令：`PYTHONPATH=src .venv/bin/python scripts/check_overfitting.py && PYTHONPATH=src .venv/bin/python -m agent_gateway.cli.minod --check-contracts && PYTHONPATH=src .venv/bin/python -m agent_gateway.cli.minod --check-config-schema`
- 期望：全部 exit 0；mypy 目标模块无错误。

**依赖 / 规模**：G2、G3 / M

- [x] 记录当前目标模块及其测试的 mypy 错误基线。
- [x] 逐文件替换动态响应解析并补成功/失败用例；对应测试中的动态 dict/`Any` 断言改为类型化模型或 `JsonValue`。
- [x] 将对应模块及其测试加入 mypy 严格列表。
- [x] 运行完整验证命令。

## U0：Swift 动态访问基线门禁与 `ConfigValue`

**文件**

- 新建：`U/Sources/Core/ConfigValue.swift`
- 新建：`U/scripts/check-dynamic-access.py`
- 新建：`U/scripts/dynamic-access-allowlist.txt`
- 修改：`U/scripts/run-tests.sh`
- 测试：新建 `U/Tests/UtilityTests/ConfigValueTests.swift`

**接口**

- 产出：
  - `enum ConfigValue: Codable, Equatable`，case 为 `null`、`bool(Bool)`、`int(Int)`、`double(Double)`、`string(String)`、`array([ConfigValue])`、`object([String: ConfigValue])`
  - `ConfigValue.loadYAML(_ text: String) throws -> ConfigValue`
  - `ConfigValue.yamlString(sortedKeys: Bool = true) throws -> String`
  - `ConfigValue.jsonData(pretty: Bool = true, sortedKeys: Bool = true) throws -> Data`
  - `ConfigValue.fromEncodable<T: Encodable>(_ value: T) throws -> ConfigValue`
  - `func merging(_ updates: ConfigValue, dynamicMapPaths: Set<String>, path: String = "") -> ConfigValue`
  - `func leafPaths(prefix: String = "") -> [String]`
  - `check-dynamic-access.py` 读取 `dynamic-access-allowlist.txt`，扫描 `Sources/**/*.swift` 与 `Tests/**/*.swift`

**验收**

- [x] `ConfigValueTests` 覆盖 object/array/string/int/double/bool/null、YAML/JSON 往返、未知键合并与叶子路径。
- [x] 动态访问脚本统计 `Sources/` 与 `Tests/` 中 `[String: Any]`、`as? [String: Any]` 与 `JSONSerialization`（基线 156/91/40 与 43/23/5）；白名单外新增匹配（含测试文件）失败，白名单文件计数不得增加。
- [x] `check-dynamic-access.py` 纳入 `run-tests.sh`，基线运行 exit 0。

**验证**

- 命令：`cd U && swift build`
- 命令：`python3 scripts/check-dynamic-access.py`
- 命令：`bash scripts/run-tests.sh`
- 期望：构建、脚本与测试通过；脚本输出基线文件计数。

**依赖 / 规模**：无 / M

- [x] 先建立 `ConfigValue` 与值往返测试。
- [x] 生成/记录 Sources 与 Tests 基线白名单并实现扫描脚本，固定匹配口径。
- [x] 将脚本接入 `run-tests.sh` 并验证新增未登记访问（生产与测试文件）会失败。
- [x] 运行验证命令。

## U1：配置读写、未知键保留与设置 roundtrip 类型化

**文件**

- 修改：`U/Sources/Core/ConfigManager.swift:88-141`
- 修改：`U/Sources/Core/GatewayConfigWriter.swift:35-235`
- 修改：`U/Sources/CLI/SettingsCheckCommand.swift:110-120` 及 roundtrip 断言段
- 修改（测试动态访问清零）：`U/Tests/UtilityTests/ConfigDefaultsTests.swift`、`U/Tests/UtilityTests/SettingsModelTests.swift`
- 测试：`U/Tests/UtilityTests/ConfigValueTests.swift`

**接口**

- 消费：`ConfigValue` 与现有 `AppConfig`/`Codable` 配置模型。
- 产出：
  - `ConfigManager.mergeUnknownKeys(_ updated: ConfigValue, original: ConfigValue, path: String) -> ConfigValue`
  - `ConfigManager.mergedWithTemplate(_ original: ConfigValue, _ template: ConfigValue, path: String = "") -> (value: ConfigValue, added: [String])`
  - `GatewayConfigWriter.leafPaths(_ value: ConfigValue, prefix: String = "") -> [String]`
  - `GatewayConfigWriter` 内部 payload 统一为 `ConfigValue`，最终由类型化编码写 YAML/JSON

**验收**

- [x] 未知键在多层嵌套中保留；`mcp.synonyms`、`mcp.toolDefaults` 可删除条目的现有语义不变。
- [x] `GatewayConfigWriter` 输出仍满足 `GatewayConfigSchema.covers`，未知 schema 路径仍抛 `unknownSchemaPaths`。
- [x] `SettingsCheckCommand --roundtrip`、`--coverage` 通过；`e2e-settings.sh` 通过。
- [x] `ConfigDefaultsTests.swift`、`SettingsModelTests.swift` 动态访问计数清零且原有断言等价。

**验证**

- 命令：`swift build && bash scripts/run-tests.sh`
- 命令：`bash scripts/e2e-settings.sh`
- 命令：`python3 scripts/check-dynamic-access.py`
- 期望：构建与脚本通过；`GatewayConfigWriter.swift` 的动态访问计数下降到 0，`ConfigManager.swift` 不再有 `[String: Any]`。

**依赖 / 规模**：U0 / M

- [x] 先补未知键、空对象、数组、null、`mcp.synonyms` 删除场景测试。
- [x] 将 `ConfigManager` 的 YAML 合并路径改为 `ConfigValue`。
- [x] 将 `GatewayConfigWriter` 所有 payload/merge 改为 `ConfigValue`。
- [x] 将 `SettingsCheckCommand` 的 roundtrip 断言改为类型化值比较；`ConfigDefaultsTests.swift`、`SettingsModelTests.swift` 移除 `[String: Any]`/`JSONSerialization`。
- [x] 运行验证命令并更新白名单计数。

## U2：快照与归档 manifest `Codable` 化

**文件**

- 修改：`U/Sources/Core/Archive/MemorySnapshot.swift:44-233,570-606`
- 修改：`U/Sources/Core/Archive/ConfigArchive.swift:466-477,803-807`
- 修改（测试动态访问清零）：`U/Tests/UtilityTests/MemorySnapshotTests.swift`
- 测试：`U/Tests/UtilityTests/ArchiveSchemaTests.swift`、`U/Tests/UtilityTests/ArchiveRollbackTests.swift`

**接口**

- 产出：
  - `MemorySnapshotManifest`、`MemorySnapshotEmbedder`、`MemorySnapshotCollection`、`MemorySnapshotShard` 增加 `Decodable`（或保留现有初始化并由 `JSONDecoder` 解码）
  - `MemorySnapshotValidator.validate(...)` 保持现有签名与 `ArchiveError` 错误分类
  - 快照 HTTP 请求/响应使用内部 `Encodable`/`Decodable` DTO；ConfigArchive payload 校验使用类型化结构

**验收**

- [x] manifest 缺字段、schema/version 不匹配、状态未完成、embedder 不匹配、分片点数不一致、collection 重复与路径非法仍抛对应 `ArchiveError`。
- [x] 快照导出/导入/回滚、归档 schema 与回滚测试通过；manifest 输出字段不变。
- [x] `MemorySnapshot.swift` 与 `ConfigArchive.swift`、`MemorySnapshotTests.swift` 中动态 `[String: Any]`/`JSONSerialization` 访问移除或仅保留已登记的单一适配边界。

**验证**

- 命令：`swift build && bash scripts/run-tests.sh`
- 命令：`python3 scripts/check-dynamic-access.py`
- 期望：测试通过；相关文件白名单计数下降至 0 或仅剩已登记边界。

**依赖 / 规模**：U0、U1 / M

- [x] 先为损坏 manifest 字段、类型错误与错误分类补回归断言。
- [x] 将快照 struct 改为 `Codable` 解码并在校验层保留业务校验。
- [x] 替换 ConfigArchive hash/payload 动态字典解析。
- [x] 运行验证命令并更新白名单。

## U3：Mesh/SSE/错误信封 DTO 化

**文件**

- 修改：`U/Sources/Workspace/Mesh/MeshClient.swift:91-172`
- 修改：`U/Sources/Core/SSEParser.swift:53`
- 修改：`U/Sources/Core/GatewayErrorEnvelope.swift:6`
- 修改：`U/Sources/Core/URLSessionManager.swift`
- 修改（测试动态访问清零）：`U/Tests/UtilityTests/WorkspaceMeshTests.swift`、`WorkspaceProtocolTests.swift`、`GatewayErrorEnvelopeTests.swift`

**接口**

- 产出：
  - `MeshRegisterRequest`、`MeshHeartbeatRequest`、`MeshDeregisterRequest`、`MeshSendRequest`（`Encodable`）
  - `MeshCardResponse`、`MeshServicesResponse`、`MeshSendResponse`、`MeshErrorEnvelope`（`Decodable`）
  - `MeshClient.post<Body: Encodable, Response: Decodable>(...)` 与内部 `get<Response: Decodable>(...)`
  - `GatewayErrorEnvelope: Decodable`；SSE 事件数据解码为显式 DTO 或 `JSONValue` 适配

**验收**

- [x] 注册/心跳/注销/列表/发送请求字段与原 JSON 完全一致；缺 `card`/`services`/`message_id`、非 2xx 与 `ok=false` 返回原有 `MeshError` 语义。
- [x] SSE 事件异常 JSON、错误信封缺字段不崩溃，原有错误码展示不变。
- [x] `MeshClient.swift`、`SSEParser.swift`、`GatewayErrorEnvelope.swift`、`URLSessionManager.swift` 及对应测试文件不再用 `[String: Any]` 或 `JSONSerialization`。

**验证**

- 命令：`swift build && bash scripts/run-tests.sh`
- 命令：`python3 scripts/check-dynamic-access.py`
- 期望：Mesh/SSE/错误信封测试通过，相关白名单计数下降。

**依赖 / 规模**：U0、U1 / M

- [x] 记录现有 Mesh 请求 JSON 与错误响应样例测试。
- [x] 定义请求/响应 DTO，替换 `post`/`get` 与 `send` 的字典中转。
- [x] 将错误信封和 SSE 数据解析改为 Codable/显式边界。
- [x] 运行验证命令。

## U4：MCP 链路 DTO 化

**文件**

- 修改：`U/Sources/MCP/PythonScriptRunner.swift:147,161`
- 修改：`U/Sources/MCP/GatewayEntryRunner.swift:53`
- 修改：`U/Sources/MCP/PythonDaemon.swift:473`
- 修改：`U/Sources/MCP/PortProbe.swift:54,72`
- 修改：`U/Sources/MCP/MCPClient.swift:148`
- 修改（测试动态访问清零）：`U/Tests/UtilityTests/GatewayEnvironmentTests.swift`
- 测试：`U/Tests/UtilityTests/GatewayEntryRunnerTests.swift`、`ProcessRunnerTests.swift` 及新增 MCP 请求构造测试

**接口**

- 产出：各入口请求体定义 `Encodable` struct，响应/健康探测结果定义 `Decodable` struct；JSON 编解码统一 `JSONEncoder`/`JSONDecoder`。
- 消费：现有 `GatewayEntry`/MCP 启动参数与端口探测常量。

**验收**

- [x] Python 脚本、入口进程、守护进程、端口探测与 MCP 客户端发出的 JSON 字段和类型不变。
- [x] 非零退出码、进程超时、探测失败与非法响应保持现有错误语义。
- [x] 上述文件与 `GatewayEnvironmentTests.swift` 不再使用 `[String: Any]` 或 `JSONSerialization`。

**验证**

- 命令：`swift build && bash scripts/run-tests.sh`
- 命令：`python3 scripts/check-dynamic-access.py`
- 期望：MCP/进程测试通过，白名单计数下降。

**依赖 / 规模**：U0、U1 / M

- [x] 为请求体序列化字段补断言测试。
- [x] 逐文件引入 Encodable/Decodable 请求响应模型。
- [x] 移除 `[String: Any]` payload/response 与 `JSONSerialization`。
- [x] 运行验证命令。

## U5：RSS/渲染/设置探测类型化

**文件**

- 修改：`U/Sources/RSS/RSSDigestService.swift:602,691,792,1137,1211-1259`
- 修改：`U/Sources/Render/OffscreenPageRenderer.swift:29,108`
- 修改：`U/Sources/App/Setup/SetupProbe.swift:95`
- 修改：`U/Sources/Workspace/WorkspaceManager.swift:977`
- 修改（测试动态访问清零）：`U/Tests/UtilityTests/RSSDigestServiceJSONTests.swift`、`RSSQualityTests.swift`
- 测试：`U/Tests/UtilityTests/RSSParserTests.swift`、`RSSDigestServiceFetchTests.swift`、`SetupProbeTests.swift`、`WorkspaceProtocolTests.swift`

**接口**

- 产出：RSS 抓取/模型响应条目、链接列表与渲染结果定义 `Decodable`/`Encodable` 模型；不完整 JSON 抢救逻辑保留为单一受控边界。
- 消费：现有 RSS/渲染/探测协议与错误分类。

**验收**

- [x] RSS items/links、模型 JSON 缺失字段或截断响应行为与现有测试一致。
- [x] 渲染脚本输入/输出、SetupProbe、WorkspaceManager 解析行为不变。
- [x] 上述文件与 `RSSDigestServiceJSONTests.swift`、`RSSQualityTests.swift` 动态访问计数下降到 0 或仅剩已登记边界，原有断言等价。

**验证**

- 命令：`swift build && bash scripts/run-tests.sh`
- 命令：`python3 scripts/check-dynamic-access.py`
- 期望：RSS/渲染/探测测试通过，白名单计数下降。

**依赖 / 规模**：U0、U1 / M

- [x] 补 RSS 字段缺失、类型不符与部分 JSON 抢救测试。
- [x] 定义 RSS/渲染/探测 DTO 并替换动态字典访问。
- [x] 将无法避免的流式抢救解析收敛为单一边界函数。
- [x] 运行验证命令。

## U6：剩余 CLI/Graph 与契约/环境测试动态访问清零

**文件**

- 修改：`U/Sources/CLI/ArchiveCheckCommand.swift:284,372,378`
- 修改：`U/Sources/CLI/WebSearchCommand.swift:171,178`
- 修改：`U/Sources/Scanner/Graph/GraphIndexerClient.swift:337,340,353`
- 修改：`U/Sources/Scanner/Graph/GraphProtocol.swift:198`
- 修改（测试动态访问清零）：`U/Tests/UtilityTests/GatewayDomainContractTests.swift`
- 修改：`U/scripts/dynamic-access-allowlist.txt`（仅减少剩余项）
- 测试：现有 CLI/图协议测试及新增 `U/Tests/UtilityTests/GraphProtocolTests.swift`（若尚无）

**接口**

- 产出：命令 payload 与图索引 JSONL/protocol 响应使用 `Encodable`/`Decodable` 或 `ConfigValue` 边界；生成契约常量保持不变；`GatewayDomainContractTests` 以类型化模型/`ConfigValue` 构造断言。
- 消费：`GatewayConfigSchema`、`GatewayDomainContracts` 与 `GraphProtocol` 现有常量。

**验收**

- [x] CLI 检查命令、web search 请求/响应、图索引客户端、图协议与 `GatewayDomainContractTests` 测试通过。
- [x] 生产源码与测试源码白名单剩余计数为 0；生成文件与 `ConfigValue` 单一边界除外且逐项列出理由。
- [x] `python3 scripts/check-dynamic-access.py` 无违规。

**验证**

- 命令：`swift build && bash scripts/run-tests.sh`
- 命令：`python3 scripts/check-dynamic-access.py`
- 命令：`python3 scripts/check-overfitting.py`
- 期望：全部通过，白名单达到目标状态。

**依赖 / 规模**：U2、U3、U4、U5 / M

- [x] 执行前重跑基线扫描，确认剩余文件清单。
- [x] 逐文件替换动态解析并补回归测试。
- [x] 清理白名单已归零条目，保留并注明生成文件/单一边界理由。
- [x] 运行验证命令。

## U8：设置项、配置/工作区命令与旧提示词迁移动态访问清零

**文件**

- 修改：`U/Sources/App/Settings/SettingsOptions.swift`
- 修改：`U/Sources/App/SettingsCatalog.swift`
- 修改：`U/Sources/CLI/ConfigCommand.swift`
- 修改：`U/Sources/CLI/WorkspaceCommand.swift`
- 修改：`U/Sources/Core/LegacyPromptMigration.swift`
- 修改（测试动态访问清零）：`U/Tests/UtilityTests/LegacyPromptMigrationTests.swift`

**接口**

- 消费：`ConfigValue`、`AppConfig`/`Codable` 模型与 `WorkspaceCommand` 工作区协议模型。
- 产出：设置项与配置/工作区命令 JSON payload 使用 `Encodable`/`Decodable` 或 `ConfigValue`；旧提示词迁移使用 `ConfigValue` 读写 YAML。

**验收**

- [x] 设置项/配置命令/工作区命令的 JSON 字段与退出码行为不变；旧提示词迁移（含 `.bak` 与废纸篓语义）不变。
- [x] 上述源文件与 `LegacyPromptMigrationTests.swift` 动态访问计数清零，原有断言等价。
- [x] 对应现有测试与 `swift build` 通过。

**验证**

- 命令：`swift build && bash scripts/run-tests.sh`
- 命令：`python3 scripts/check-dynamic-access.py`
- 期望：测试通过，相关白名单计数下降至 0。

**依赖 / 规模**：U0、U1 / M

- [x] 补设置项、配置/工作区命令与迁移测试的字段断言。
- [x] 逐文件替换动态字典访问为 `ConfigValue` 或 `Codable` DTO。
- [x] 运行验证命令并更新白名单。

## U9：面板/平台协议、资源定位与本地化动态访问清零

**文件**

- 修改：`U/Sources/App/UI/PanelManager.swift`
- 修改：`U/Sources/Clipboard/ClipboardPanelController.swift`
- 修改：`U/Sources/Translation/TranslationPanelController.swift`
- 修改：`U/Sources/Platform/PanelProtocol.swift`
- 修改：`U/Sources/Core/GatewayResources.swift`
- 修改：`U/Sources/Core/L10n.swift`

**接口**

- 消费：`EventBus` 类型化键、`ConfigValue` 与现有 `L10n` 语言包结构。
- 产出：面板事件/事件载荷改用类型化 `EventKey` 载荷与显式 DTO，消除 `[String: Any]`；资源与语言包加载用 `Codable` 或 `ConfigValue` 解码。

**验收**

- [x] 面板显示/关闭、剪贴板与翻译面板行为不变；语言包加载与 `refreshAllTitles()` 行为不变；资源定位失败返回现有错误。
- [x] 上述 6 个源文件动态访问计数清零，不违反面板零引用 PanelManager 与 EventBus 类型化键不变量。
- [x] 对应现有测试与 `swift build` 通过。

**验证**

- 命令：`swift build && bash scripts/run-tests.sh`
- 命令：`python3 scripts/check-dynamic-access.py`
- 期望：测试通过，相关白名单计数下降至 0。

**依赖 / 规模**：U0、U1 / M

- [x] 补面板事件载荷、资源定位与语言包加载的回归断言。
- [x] 逐文件替换动态访问为类型化载荷、`Codable` 或 `ConfigValue`。
- [x] 运行验证命令并更新白名单。

## U7：门禁与文档固化

**文件**

- 修改：`U/scripts/check-dynamic-access.py`（空白名单/例外说明与稳定退出码）
- 修改：`U/scripts/run-tests.sh`（确认新门禁在测试入口执行）
- 修改：`U/AGENTS.md`（记录全仓生产与测试代码禁止动态访问的规则）
- 修改：`U/.claude/docs/architecture/config.md`（记录 `ConfigValue` 边界与配置保真约定）
- 测试：`U/Tests/UtilityTests/ConfigValueTests.swift`（门禁相关样例，若脚本测试放在 Python 侧则按实际入口记录）

**接口**

- 产出：`check-dynamic-access.py` 支持默认检查（扫描 `Sources/` 与 `Tests/`）、输出违规文件与计数；`run-tests.sh` 调用失败即退出非零。

**验收**

- [x] 新生产代码或测试代码新增 `[String: Any]` 或 `JSONSerialization` 时门禁失败；修改生成文件不误报。
- [x] `AGENTS.md` 与配置架构文档记录一次全仓类型化边界规则、测试同口径、例外清单与验证命令。
- [x] 两仓最终验证命令全部通过，工作树不含临时文件或生成物变更；全仓 Sources 与 Tests 白名单计数为 0（仅逐项注明的生成文件/单一适配边界）。

**验证**

- 命令：`swift build && bash scripts/run-tests.sh && bash scripts/e2e-settings.sh && python3 scripts/check-overfitting.py`
- 命令：`python3 scripts/check-dynamic-access.py`
- 命令（G）：`PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t . && .venv/bin/ruff format --check src tests scripts && .venv/bin/ruff check src tests scripts && PYTHONPATH=src .venv/bin/python scripts/check_overfitting.py && PYTHONPATH=src .venv/bin/python -m agent_gateway.cli.minod --check-contracts && PYTHONPATH=src .venv/bin/python -m agent_gateway.cli.minod --check-config-schema`
- 期望：全部 exit 0；最终检查点 E 记录实际输出与耗时。

**依赖 / 规模**：G4、U6、U8、U9 / S

- [x] 先验证门禁对新增违规样例返回非零。
- [x] 更新 `run-tests.sh`、`AGENTS.md` 与配置架构文档。
- [x] 运行两仓最终验证并记录结果。
- [x] 停在检查点 E，等待用户确认后再考虑提交。

## 执行结果（2026-12-22）

- 范围：用户确认一次全仓改造并纳入测试强制改造；G0-G4、U0-U9 及 G5 全仓 mypy strict 补齐全部完成；收尾阶段经用户明确授权纳入本轮提交推送。
- Review：两轮独立 fresh-context review；utility 6 项、gateway 8 项可执行问题已修复并补回归测试；复核修复 `config_loader` 日期节点转 ISO 字符串、`require_object` 递归 JSON 校验（嵌套非法键/非有限数/循环引用拒绝）、`token_proxy` 测试状态隔离、`strength`/`summarize.constants` 去掉 `raw: Any`、脚本本地导入（`scripts._eval_env`/`scripts.export_annotation_set`）、移除全局 `ignore_missing_imports` 改为四项第三方局部 overrides、补 `test_mypy_covers_full_repo` 断言与门禁/安装文档（`.agent/profile.yaml`、`.agent/environment.md`、PR 模板）。
- utility：`bash scripts/run-tests.sh` 通过（253 tests，9/9 检查，dynamic access 2 hits / 2 files 均为已登记单一边界，overfitting 536 files 0 findings）；`bash scripts/e2e-settings.sh` 通过（coverage 127/127、roundtrip ok、72 生成键、14 分类渲染、生产配置哈希未变）；`swift test` 253 tests 0 failures；release 构建通过。
- agent-gateway：`.venv/bin/mypy` strict 全仓 `src`/`tests`/`scripts` 380 source files `Success: no issues found`；`ruff format --check` 429 files / `ruff check` 通过；全量 unittest `Ran 1487 tests, OK (skipped=1)`；`check_overfitting.py` 513 files 0 findings；`--check-contracts`、`--check-config-schema`、`pip check`、`git diff --check` 通过；`cast(Any)` 与 `type: ignore` 扫描为 0。
- VM 隔离端到端（L3，`utility-env`）：utility 隔离 HOME 全部检查通过（`settings-check` coverage 127/127、roundtrip ok、render 14 categories；`archive-check` roundtrip ok；`workspace-check --state/--roundtrip` workspaces 1/selected ws-probe/roundtrip ok；`setup-check` 符合预期）输出 `UTILITY_VM_E2E_OK`；gateway 使用锁文件对齐的临时依赖覆盖层后 `--check-config-schema` ok、`--check-contracts` ok、隔离 `--check` passed、349 定向 unittest OK（27.501s）、边界探针 `BOUNDARY_PROBE_OK`，输出 `GATEWAY_VM_E2E_OK`。VM 全量 unittest discover 运行 10 分钟未结束，已终止（未定位具体用例）；运行记录见 `.agent/sandbox.md`；VM 与宿主临时文件均已移入废纸篓，VM 已停。
- 残余限制：mypy 仅对第三方无 stubs 的 `yaml`/`mem0`/`jieba`/`onnxruntime` 使用局部 `ignore_missing_imports` 覆盖，不使用全局忽略或 `follow_imports="silent"`；VM 未重复 wheel 构建安装，未做真实 GUI 点击与真实 LLM 调用；VM 契约校验需宿主锁文件对齐的临时依赖覆盖层（VM 既有 mcp-venv 版本漂移导致 pydantic schema `title` 差异）；VM 全量测试未完成，以宿主全量 1487 tests 与 VM 349 定向 tests 作为证据。
