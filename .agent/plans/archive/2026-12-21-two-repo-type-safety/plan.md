# 两仓静态类型边界与动态字典收敛实施计划

**目标：** 在不改变对外契约、持久化格式与用户行为的前提下，把 `agent-gateway` 与 `utility` 边界处的动态字典、`Any` 与手工字段解析收敛为类型化模型，并建立两仓可执行的静态检查门禁。
**背景：** `agent-gateway` 的配置、快照、契约构建与服务边界大量使用 `dict`/`obj["field"]`；`utility` 的 Swift 源码（166 文件、33 个命中文件）中存在 156 处 `[String: Any]`、91 处 `as? [String: Any]`、40 处 `JSONSerialization` 与 202 处字典字面量下标模式，测试源码（34 文件、8 个命中文件）中另有 43 处 `[String: Any]`、23 处 `as? [String: Any]`、5 处 `JSONSerialization`，已有 `Codable` 模型被绕过，字段名和层级错误只能在运行时暴露。
**架构：** 一次全仓改造：`agent-gateway` 负责共享协议与契约，按 `core → services → mcp` 边界引入 `JsonValue`、`TypedDict`/dataclass 与分模块 mypy 门禁（目标模块及其测试文件同列）；`utility` 以 `ConfigValue` 类型化树、`Codable` DTO 和动态访问白名单一次性收敛 `Sources/` 与 `Tests/` 全部 Swift 文件中的 `[String: Any]` 与 `JSONSerialization`。两仓共享的契约文件与 wire format 保持不变。
**技术栈：** Python 3.12 / unittest / ruff / mypy（拟新增 dev 依赖）；Swift 5.9+ / AppKit / SPM / Yams 6.x / Python 契约校验脚本。
**计划状态：** 已完成（2026-12-22：全仓 G0-G5/U0-U9 实现、两轮 review、VM 隔离端到端与 1.3.19 部署核验；执行记录见 tasks.md）
**依据：** 用户 2026-12-21 对类型检查方案的提问与「utility 层也是，去检查」的只读检查要求；用户 2026-12-22 修正「只覆盖边界与热点模块，不一次全仓改造」为一次全仓改造、并要求测试纳入强制改造；`G/CLAUDE.md`、`U/AGENTS.md`、`U/.agent/status.md`；两仓只读盘点结论与 `project_lookup`/`project_impact` 结果。

## 非目标

- 不改变 REST、MCP、Mesh、配置、快照、归档的 wire format 与用户可见行为。依据：本次是内部类型化重构；任何字段变化须先改 `G/contracts/` 并同步消费方。
- 不新增用户功能，不修改 `agent-gateway` 的配置语义、默认值、契约 manifest 顺序与顶层 `contract_version`。依据：用户要求两仓调整计划，不是协议升级。
- 不手改生成文件 `U/Sources/Core/GatewayConfigSchema.swift`、`U/Sources/Core/GatewayDomainContracts.swift` 与 `U/Sources/Gateway/*`。依据：生成文件由脚本与契约导出器维护。
- 第三方 SDK（`.build`、依赖源码）与构建产物不纳入强制改造；测试代码与生产代码同口径纳入强制改造，不得保留 `[String: Any]`、`as? [String: Any]` 与 `JSONSerialization` 动态访问。依据：用户 2026-12-22 修正「测试纳入强制改造」。
- 不修改 `agent-vibe` 或其他仓库；两仓仅按本计划执行类型化改造与文档契约同步。依据：用户要求两仓一次改造，未授权范围外改动。
- 不改变已批准的跨仓协议化架构与依赖方向 `utility → agent-gateway`。依据：`U/.agent/plans/archive/2026-12-21-cross-repo-protocolization/plan.md` 与 `G/CLAUDE.md`。

## 全局约束

- 仓库根：`G = agent-gateway`、`U = utility`；文档内路径相对各仓根引用，执行文件操作时使用绝对路径。
- 依赖方向：`G/src/agent_gateway/core` 不得 import `services`；领域服务不得 import `services.mcp`；`core` 只依赖标准库，Pydantic 仅在服务/API 边界使用。
- 契约文本与 JSON 输出字段名保持原样；类型模型的字段映射必须有契约测试或现有行为测试覆盖。
- 类型化失败必须是显式错误：缺失字段、类型错误、未知枚举值不得静默降级为默认值；现有错误码与 HTTP/CLI 退出码保持兼容。
- 动态访问门禁只允许减少：`U/scripts/check-dynamic-access.py` 扫描 `Sources/**/*.swift` 与 `Tests/**/*.swift`，白名单计数不得增加，最终全仓 Sources 与 Tests 清零（仅允许生成文件或单一适配边界列入白名单并逐项注明理由）；`G` 的 mypy 严格模块列表不得减少。
- 一次全仓改造：范围覆盖两仓全部生产源码与测试源码，不按模块分批豁免；`G` 测试中动态 dict/`Any` 断言同步改为类型化模型或 `JsonValue` 边界，对应测试文件与全仓 `src`/`tests`/`scripts` 同列 mypy strict。
- 删除或替换旧文件一律先移动到废纸篓；禁止直接 `rm`。
- 每完成一个检查点停下复核；未获执行确认前不得修改实现文件或提交。
- 所有改动需遵守两仓注释规则：禁止无用、一次性、大段注释；代码内注释超过 80 字即禁止写入。

## 复杂度追踪

无。两仓现有规则均允许以类型边界与静态检查重构；本计划不引入跨仓新依赖或未授权架构变更。

## 假设

- 假设 A：契约字段与 wire format 不变时，两轨可并行推进；若类型建模发现契约字段缺失或歧义，先记录并暂停该任务，按 `G/docs/contracts.md` 同步契约后再继续。
- 假设 B：`utility` 的 `Yams` 可稳定在单一适配层将 YAML 映射为 `ConfigValue`，业务代码不直接接触 `[String: Any]`；若 Yams API 无法覆盖某种 YAML 标量，保留单一适配层转换并记录样例。
- 假设 C：`agent-gateway` 现有 `.venv` 可安装 mypy 作为 dev 依赖，且对 `core` 无第三方类型 import 问题；若安装受阻，先用 `pyright` 或本地可用类型检查器替代并保持相同模块门禁。
- 假设 D：`utility` 的动态访问门禁口径固定为 `Sources/**/*.swift` 与 `Tests/**/*.swift` 中 `[String: Any]`、`as? [String: Any]` 与 `JSONSerialization`（基线：Sources 166 文件 156/91/40，Tests 34 文件 43/23/5）；字典字面量下标 202 处仅作为盘点参考，不纳入自动门禁以免误报，执行 U0 时以脚本重扫结果为准冻结白名单并全量清零。
- 假设 E：现有 `ConfigManager.maxConfigBytes = 1 MiB`、配置模板合并、未知键保留与快照校验语义不可回退；类型化只替换实现，不改变优先级或合并结果。

## 证据与影响范围

| 核对项 | 事实与证据 | 影响判断 |
| --- | --- | --- |
| G 配置与快照 | `G/src/agent_gateway/core/config.py:41-169` 使用 `_YAML_FALLBACKS` 与 `object` 原始节点；`G/src/agent_gateway/services/memory/snapshot.py:321-480` 使用 `dict`、`manifest.get` 与手工字段校验 | 优先类型化配置节点与快照 manifest；`project_impact` 显示 `config.py` 有 57 个调用文件（截断），`snapshot.py` 有 29 个调用文件（截断），必须保持 accessor 与错误语义兼容 |
| G 契约构建 | `G/src/agent_gateway/cli/contracts.py:34-64` 契约清单与入口使用类型化结构，但构建器输出仍以 JSON dict 组装 | 契约输出保留 JSON 视图，输入侧改为类型化定义，不改变 16 契约与 manifest 顺序 |
| U 配置写入 | `U/Sources/Core/GatewayConfigWriter.swift:35-102` 通过 `[String: Any]` 读取/合并/写出配置；`:104-235` 使用 `merge`、`serverPayload`、`mergeMemory` 与 `JSONSerialization` | 配置写入是最高收益改造点；保留 schema 覆盖检查与未知键保留语义 |
| U 配置读取 | `U/Sources/Core/ConfigManager.swift:52-63,88-141` 主解码已用 `YAMLDecoder().decode(AppConfig.self)`，但 `mergedWithUnknownKeys`、`mergedWithTemplate`、`leafNames` 使用 `[String: Any]` | 以 `ConfigValue` 承接未知键树，不改 `AppConfig` 编码行为 |
| U 快照/归档 | `U/Sources/Core/Archive/MemorySnapshot.swift:51-230` 已有 manifest 强类型结构但仍手工解析 `[String: Any]`；`ConfigArchive.swift:466-477,803-807` 仍有动态 JSON 路径 | manifest 结构改为 `Decodable`，保留 `ArchiveError` 分类与详细错误文本 |
| U 网络与解析 | `U/Sources/Workspace/Mesh/MeshClient.swift:91-172` 已有 `MeshCard: Codable` 却用 `[String: Any]` 中转；`RSS/RSSDigestService.swift:602,691,792,1137,1211-1259`、`SSEParser.swift:53`、`GatewayErrorEnvelope.swift:6` 仍有动态解析 | 分 DTO 迁移；`project_impact` 取得 `MeshClient` 调用方 `WorkspaceCommand.swift` 与 `WorkspaceMeshCoordinator.swift`，需回归工作区列表/发消息 |
| U 设置检查 | `U/Sources/CLI/SettingsCheckCommand.swift:110-120` 的 roundtrip 直接 `Yams.load` 后对 `[String: Any]` 下标操作；全文件 24 处 `[String: Any]` | 用 `ConfigValue`/类型值断言替换，保留未知键与 legacyExtra 回归语义 |
| 全仓盘点 | U 侧 `Sources/**/*.swift` 166 文件命中 33 个（156/91/40）；`Tests/**/*.swift` 34 文件命中 8 个（43/23/5），命中测试为 `ConfigDefaultsTests`、`GatewayDomainContractTests`、`GatewayEnvironmentTests`、`LegacyPromptMigrationTests`、`MemorySnapshotTests`、`RSSDigestServiceJSONTests`、`RSSQualityTests`、`SettingsModelTests` | 所有命中源文件与测试文件都分配到具体任务，门禁扫描范围为 Sources 与 Tests，最终计数清零 |
| 索引限制 | `project_impact` 对 `Sources/Core/GatewayConfigWriter.swift`、`MemorySnapshotValidator` 等目标未返回调用边；`MeshClient` 返回 4 条调用边 | 不把「未返回调用边」解释为无影响；执行前按文件清单、测试与调用搜索复核，并在任务验证中覆盖直接调用方 |

## 取舍

| 决策 | 代价 | 什么证据会让我改主意 |
| --- | --- | --- |
| Python 以 mypy strict 全仓 `src`/`tests`/`scripts` 作为主门禁（仅四项第三方无 stub 局部 overrides） | 新增 dev 依赖与类型配置维护成本；初期存在存量 ignore/基线 | 本地无法安装或现有依赖导致 mypy 大面积误报，且 pyright 能显著降低误报时改用 pyright |
| Swift 以 `ConfigValue` 统一未知键树，而不是扩展 `AppConfig` 覆盖全部未知键 | 引入一层值类型与适配代码；YAML 标量映射需要测试 | 现网配置出现无法用该值类型表达的 YAML 标签/标量，且影响真实配置读写时扩展类型或采用另一种专用表示 |
| 动态访问白名单按文件计数递减 | 迁移期间白名单文件仍可存在历史访问；不自动阻止同文件内新增 | 门禁发现同文件新增访问对风险显著，则改为按函数/行级基线检查 |
| 一次全仓改造：覆盖 Sources 与 Tests 全部文件，动态访问清零 | 改动面扩大到 33 个源文件与 8 个测试文件，回归面与工时增加 | 全仓盘点显示改动超过单次迭代可验证范围时，按任务检查点分批验收，但不按模块豁免 |
| 计划经用户批准后一次执行并在收尾时授权提交推送 | 改动面覆盖两仓生产与测试代码 | 如需回退按本轮提交前状态恢复 |

## 交付分档

| 阶段 | 范围 | 交付标准 |
| --- | --- | --- |
| MVP | G0、U0、G1、U1 | 两仓基线与动态访问门禁（Sources + Tests）可运行；配置读写与设置 roundtrip 使用类型化模型，原有测试通过 |
| 完整版 | G2-G4、U2-U6、U8、U9 | 全仓所有命中源文件与测试文件完成类型化或收敛为单一适配边界；两仓上一条检查点全部通过 |
| 增强 | U7 与收尾 | 全仓 Sources 与 Tests 动态访问计数清零（仅生成文件/单一适配边界白名单并注明理由）；mypy 目标模块及其测试无错误；文档与检查脚本固化 |

## 存储与迁移

| 场景 | 行为 |
| --- | --- |
| 首次运行（无数据文件） | 不新增持久化文件；配置文件与快照写入格式保持现有格式 |
| 有旧格式数据 | 配置文件、`agent-gateway.yaml`、memory snapshot manifest、archive manifest 按现有格式读取，不做字段迁移或重写；未知键保留规则保持 |
| 数据文件解码失败 | 继续使用现有错误分类与错误消息文本；类型化解码失败映射到原有 `ArchiveError`/`SnapshotError`，不覆盖原文件；配置文件 apply 校验失败沿用临时校验与 `.bak` 机制 |
| 旧版本程序写回 | 不改变写回格式与排序/缩进约定；GatewayConfigWriter 输出仍是合法 YAML/JSON，旧版本可读；ConfigManager 保留未知键 |
| 旧版本读到新数据 | 不产生新数据格式；如未来类型化暴露真实字段歧义，暂停并提升契约版本，不静默兼容旧解析 |

## 性能与资源预算

| 项 | 上限 | 超限行为 | 超限后续跑与完整性 | 验收基线 |
| --- | --- | --- | --- | --- |
| 配置文件读取/写入 | 沿用 `ConfigManager.maxConfigBytes = 1048576` 字节 | 拒绝写入并返回现有 `fileTooLarge` 错误 | 不覆盖原文件；保留 `.bak`；返回具体字节数 | 配置与设置 roundtrip 测试通过 |
| 快照 manifest 读取 | 沿用现有快照文件与分片校验，不增加全量重写 | 校验失败返回 `snapshotInvalid`/`snapshotPointMismatch` 等现有错误 | 保留原有 manifest 与分片，不删除失败目标 | 快照校验与导入测试通过 |
| 类型检查门禁单次运行 | 目标 120 s 内完成（开发机冷启动可单独测量） | 超时作为本地门禁失败单独报告，不阻断业务代码运行 | 按模块分批执行并在检查点记录耗时；后续拆分模块级命令 | `mypy` 目标模块与 Swift 检查在本地完成记录 |
| 动态访问扫描 | 目标 5 s 内完成 | 扫描失败返回非零并列出文件与模式 | 扫描只读且可重复执行，不修改源码 | `python3 scripts/check-dynamic-access.py` 通过 |

## 文件结构

| 文件 | 动作 | 职责 |
| --- | --- | --- |
| `G/src/agent_gateway/core/types.py` | 新建 | 共享 `JsonValue` 与类型化解析辅助 |
| `G/src/agent_gateway/core/config_loader.py`、`core/config.py`、`core/config_schema.py` | 修改 | 配置文档类型化读取与 accessor 边界解析 |
| `G/src/agent_gateway/services/memory/snapshot.py` | 修改 | snapshot manifest dataclass、校验与 CLI 类型化 |
| `G/src/agent_gateway/services/mesh/models.py`、`services/mesh/api.py`、`services/proxy/proxy_client.py` | 修改 | 服务请求/响应与配置对象边界类型化 |
| `G/src/agent_gateway/services/quality/*`、`services/retrieval/tuning.py`、`llm/client.py`、`services/fetch/*` | 修改 | 剩余热点解析类型化与调用方适配 |
| `G/scripts/check_overfitting.py` | 保持 | 既有过拟合门禁，不在本计划改动 |
| `G/pyproject.toml`、`G/tests/test_typed_boundaries.py` | 修改/新建 | mypy 配置与类型回归测试 |
| `U/Sources/Core/ConfigValue.swift` | 新建 | 类型化 JSON/YAML 值树、合并与输出适配 |
| `U/Sources/Core/GatewayConfigWriter.swift`、`ConfigManager.swift` | 修改 | 配置写入、未知键保留、模板合并改为 `ConfigValue` |
| `U/Sources/Core/Archive/MemorySnapshot.swift`、`ConfigArchive.swift` | 修改 | manifest/id/hash 类型化 `Codable` 解析与校验 |
| `U/Sources/Workspace/Mesh/MeshClient.swift`、`Core/SSEParser.swift`、`Core/GatewayErrorEnvelope.swift`、`Core/URLSessionManager.swift` | 修改 | Mesh 请求/响应与 SSE/错误信封/网络参数 DTO |
| `U/Sources/MCP/*`、`Sources/RSS/RSSDigestService.swift`、`Sources/Render/OffscreenPageRenderer.swift`、`Sources/App/Setup/SetupProbe.swift`、`Sources/Workspace/WorkspaceManager.swift` | 修改 | MCP、RSS、渲染与探测解析类型化 |
| `U/Sources/CLI/ArchiveCheckCommand.swift`、`CLI/WebSearchCommand.swift`、`Sources/Scanner/Graph/GraphIndexerClient.swift`、`Scanner/Graph/GraphProtocol.swift` | 修改 | CLI 与图协议动态访问清零 |
| `U/Sources/App/Settings/SettingsOptions.swift`、`Sources/App/SettingsCatalog.swift`、`Sources/CLI/ConfigCommand.swift`、`Sources/CLI/WorkspaceCommand.swift`、`Sources/Core/LegacyPromptMigration.swift` | 修改 | 设置项、配置/工作区命令与旧提示词迁移动态访问清零 |
| `U/Sources/App/UI/PanelManager.swift`、`Sources/Clipboard/ClipboardPanelController.swift`、`Sources/Translation/TranslationPanelController.swift`、`Sources/Platform/PanelProtocol.swift`、`Sources/Core/GatewayResources.swift`、`Sources/Core/L10n.swift` | 修改 | 面板/平台协议、资源定位与本地化零散动态访问清零 |
| `U/Sources/CLI/SettingsCheckCommand.swift` | 修改 | roundtrip/解析检查改用类型化值 |
| `U/Tests/UtilityTests/ConfigDefaultsTests.swift`、`SettingsModelTests.swift`、`MemorySnapshotTests.swift`、`RSSDigestServiceJSONTests.swift`、`RSSQualityTests.swift`、`GatewayDomainContractTests.swift`、`GatewayEnvironmentTests.swift`、`LegacyPromptMigrationTests.swift` | 修改 | 8 个命中测试文件动态访问清零并保持断言等价 |
| `U/scripts/check-dynamic-access.py`、`U/scripts/dynamic-access-allowlist.txt` | 新建 | Swift 动态访问统计（Sources + Tests）与只减白名单门禁 |
| `U/scripts/run-tests.sh`、`U/AGENTS.md`、`U/.claude/docs/architecture/config.md` | 修改 | 接入新检查与记录类型化约定 |

## 依赖图

```mermaid
flowchart TD
    G0[G0 Python 门禁基线] --> G1[G1 核心配置类型层]
    G0 --> G2[G2 快照与归档清单]
    G0 --> G3[G3 服务边界类型化]
    G1 --> G2
    G1 --> G3
    G2 --> G4[G4 剩余热点与 mypy 收口]
    G3 --> G4
    U0[U0 Swift 动态访问基线] --> U1[U1 ConfigValue 与配置读写]
    U0 --> U2[U2 快照与归档 manifest]
    U1 --> U2
    U1 --> U3[U3 Mesh/SSE/错误信封 DTO]
    U1 --> U4[U4 MCP 链路 DTO]
    U1 --> U5[U5 RSS/渲染/设置探测类型化]
    U1 --> U8[U8 设置项/配置命令/迁移清零]
    U1 --> U9[U9 面板/资源/本地化清零]
    U2 --> U6[U6 CLI/Graph 与契约环境测试清零]
    U3 --> U6
    U4 --> U6
    U5 --> U6
    U8 --> U7[U7 门禁与文档固化]
    U9 --> U7
    G4 --> U7
    U6 --> U7
```

两轨在契约不变前提下可并行；若任务发现契约字段歧义，先停该任务并按 `G/docs/contracts.md` 同步契约与 `contracts/*.json`。

## 任务索引

详细验收、验证命令与步骤见 [tasks.md](tasks.md)：

- `G0` Python 类型门禁与共享 `JsonValue`
- `G1` 核心配置类型层
- `G2` 记忆快照与归档清单类型化
- `G3` Mesh/Proxy 边界类型化
- `G4` 剩余热点解析与 mypy 目标模块收口
- `U0` Swift 动态访问基线门禁与 `ConfigValue`
- `U1` 配置读写、未知键保留与设置 roundtrip 类型化
- `U2` 快照与归档 manifest `Codable` 化
- `U3` Mesh/SSE/错误信封 DTO 化
- `U4` MCP 链路 DTO 化
- `U5` RSS/渲染/设置探测类型化
- `U6` 剩余 CLI/Graph 与契约/环境测试动态访问清零
- `U8` 设置项、配置/工作区命令与旧提示词迁移动态访问清零
- `U9` 面板/平台协议、资源定位与本地化动态访问清零
- `U7` 门禁与文档固化

## 检查点

- 检查点 A（G0、U0 后）：两仓基线检查可运行，白名单（覆盖 Sources 与 Tests）与 mypy 配置只读可复现，现有门禁不下降。
- 检查点 B（G1、U1 后）：配置写入/读取、未知键保留与 `e2e-settings.sh` 通过；核心配置模块及对应测试 mypy 通过。
- 检查点 C（G2、U2 后）：快照/归档校验与导入测试通过；Swift 归档相关动态访问从源文件与测试文件中移除。
- 检查点 D（G3、G4、U3、U4、U5、U6、U8、U9 后）：全仓所有命中源文件与测试文件完成类型化；Mesh、SSE、MCP、RSS、渲染、探测、CLI/Graph、设置、面板路径回归通过；白名单仅剩生成文件或已批准单一边界。
- 检查点 E（G4、U6、U8、U9、U7 后）：全仓 Sources 与 Tests 动态访问计数清零（仅明确白名单）；两仓完整验证命令通过；文档与门禁固化。

## 未覆盖输入类

| 输入或条件 | 期望行为 | 对应任务 |
| --- | --- | --- |
| YAML 缺失、为 null、未知嵌套键 | 配置读取按现有默认值/空值语义处理；未知键保留不丢失 | G1/U1 |
| 配置超过 1 MiB 或临时校验失败 | 拒绝写入并保留原文件；返回现有错误 | U1 |
| 快照 manifest 缺字段、类型错误、点数不一致、重复 collection | 返回既有 `snapshotInvalid`/`snapshotPointMismatch` 分类，不静默继续 | G2/U2 |
| Mesh 响应缺 `card`/`services`/`message_id` 或非 2xx | 返回 `MeshError` 或现有失败语义，不返回空成功 | U3 |
| SSE 事件 JSON 损坏或错误信封缺字段 | 解析失败不吞掉事件；错误码保持现有展示 | U3 |
| RSS/LLM JSON 字段缺失或类型不符 | 按现有容错边界返回失败或空列表，不触发崩溃 | G4/U5 |
| 动态访问扫描遇到生成文件/测试文件 | 测试文件与生产文件同口径，未登记即失败；仅生成文件与单一适配边界可列白名单 | U0/U6/U7/U8/U9 |

## 风险与回滚

| 风险 | 影响 | 缓解 | 回滚 |
| --- | --- | --- | --- |
| 类型化解码错误文本或错误分类变化，破坏现有测试/调用方 | 中 | 保留 `ArchiveError`、`SnapshotError`、`MeshError` 与 CLI 退出码；先补针对性回归测试 | 执行前保存 `git diff -- <任务文件> > /tmp/type-safety-<task>.patch`；若仅本任务改动且工作树未分叉，执行 `git apply -R /tmp/type-safety-<task>.patch`；否则按任务备份文件恢复并重跑测试 |
| `ConfigValue` 合并/排序改变配置内容，导致用户未知键丢失或设置读回变化 | 高 | 以 `ConfigManager` 现有未知键、`dynamicMapPaths` 与 `SettingsCheckCommand` roundtrip 行为为验收；增加未知键保真测试 | 恢复 `ConfigManager.swift`、`GatewayConfigWriter.swift` 与 `ConfigValue.swift` 的任务前备份；用 `.bak` 配置恢复并运行 `e2e-settings.sh` |
| mypy 首次引入暴露大量动态代码，训练式 ignore 掩盖问题 | 中 | 只对目标模块启用严格选项，逐任务扩大模块列表；禁止新增 ignore，错误按模块基线记录 | 回滚 `pyproject.toml` 的 mypy 配置与对应任务模块；不影响运行时 |
| Swift 动态访问白名单被误放宽或计数漂移 | 中 | 白名单只允许下降；脚本在 `run-tests.sh` 中失败即阻断；生成文件路径单列 | 恢复 `scripts/dynamic-access-allowlist.txt` 任务前备份并重跑脚本 |
| 测试代码改类型化断言弱化覆盖 | 中 | 逐文件替换动态访问时保留原有断言值，并补类型化断言与损坏输入用例；以现有测试通过为基线 | 恢复测试文件任务前备份并重跑测试 |
| 全仓改造触及非热点模块引入回归 | 中 | 按任务分批验证并跑完整测试命令；非热点模块只做最小等价替换，不改业务逻辑 | 恢复任务前 `git diff` patch（`git apply -R`）或文件备份后重跑 |
| 两仓契约字段理解不一致导致 DTO 与真实响应错位 | 高 | 以 `G/contracts/*.json` 为权威；每个协议 DTO 增加契约字段同步测试；发现歧义暂停该任务 | 暂停相关任务，删除该任务新增 DTO 文件（移到废纸篓）并恢复被改文件备份；重跑两仓契约测试 |

## 开放问题

- 无。类型检查器在 G0 落地时固定为 mypy；若安装受阻按假设 C 替换并记录到任务证据，不改变模块门禁目标。

## 批准记录

- 状态：已批准并执行（2026-12-22）
- 修订：2026-12-22 用户修正范围——「只覆盖边界与热点模块，不一次全仓改造」改为一次全仓改造；「测试不纳入强制改造、允许测试保留动态断言」改为测试纳入强制改造；新增 U8、U9 覆盖剩余源文件与命中测试文件，门禁与验收口径同步覆盖 `Sources/` 与 `Tests/`
- 批准人：用户
- 批准时间：2026-12-22（用户指令「开始，改完 review(最少两次)，然后端到端虚拟机隔离验证」）
- 执行结果：见 [tasks.md](tasks.md) 执行结果（2026-12-22）与 `.agent/sandbox.md` 运行记录；未提交任何改动。
