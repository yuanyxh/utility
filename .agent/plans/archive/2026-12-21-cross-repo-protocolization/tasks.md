# 跨仓协议化任务清单

仓库约定：`G = agent-gateway`、`U = utility`（同级工作区下的仓库根）。
规则：每个小计划完成后停止等用户检查；未获确认不进入下一小计划；不自动提交。

- [x] P0 契约框架与门禁（依赖：无，规模：L）
  - [x] G：`contracts.py` 增加契约 registry、统一 `contract_version`（保留 graph 领域字段 `schema_version`）、manifest 导出
  - [x] G：新增 `tests/test_contracts_sync.py`（临时导出 vs 已提交 `contracts/`）与 `minod --check-contracts`
  - [x] G：`tests/test_no_host_coupling.py` 扩展禁止读取 U 契约副本/宿主文件
  - [x] U：新建统一校验 `scripts/check-contracts.py`，覆盖 env/entries/graph/data/prompts
  - [x] U：旧 `check-*.py` 改为薄入口复用统一模块；`package-utility.sh` 接入统一校验
  - [x] 产出旧 `.utility` 目录与过期兼容分支扫描清单（实际移除在 P4/P9，按清单执行）→ `p0-legacy-scan.md`
  - [x] 验证：`cd G && PYTHONPATH=src python -m unittest discover -s tests -t .`；`cd U && bash scripts/run-tests.sh`；漂移演练（改一个契约键）须被拦截
  - 用户检查门 A：以上全绿且漂移演练结果经用户确认
  - 证据（2026-12-21）：gateway 全量 unittest 1349 OK（gateway agent 回报）、ruff format/check 通过、`--check-contracts` exit 0；utility `check-contracts.py` exit 0（env/entries/graph/data/prompts 5 项）、四个旧薄入口 exit 0、`run-tests.sh` exit 0（含 203 Swift tests、overfitting 0 findings）；漂移演练（contract_version=2 + manifest 少 data）exit 1 并报 4 条 violation；env 缺键漂移实测被拦截（首次跑出的 29 条为宿主 env 解析 group 取值 bug，修后清零）

- [x] P1 全局协议（依赖：P0，规模：M）
  - [x] 盘点候选全局协议并产出评估表（状态码/错误码、响应信封、分页/截断、时间时区、ID/trace、配置优先级与空值、并发锁与原子写、版本协商、命名序列化、日志字段、健康就绪、鉴权边界），逐项标注「纳入/不纳入及理由」→ `p1-global-protocols.md`
  - [x] G：导出 `contracts/conventions.json`：命名空间化错误码注册表与 HTTP 状态映射、响应信封、分页/游标/截断字段、UTC 时间格式、ID 规则、配置优先级链、版本协商规则、状态枚举
  - [x] G：新建 `core/conventions.py` 作为全局协议常量与校验辅助单入口，各服务引用
  - [x] U：由 `conventions.json` 校验/生成 `Sources/Core/ProtocolConventions.swift`，替换手写错误码/状态字符串（与 P3/P6/P7 域契约协同）
  - [x] 验证：`cd G && PYTHONPATH=src python -m unittest discover -s tests -t .`；`cd U && swift build && bash scripts/run-tests.sh`
  - 用户检查门 B：全局协议评估表经用户确认，`conventions.json` 导出与双端常量校验通过
  - 证据（2026-12-21）：gateway `conventions.json` 纳入 manifest 共 6 契约、7 命名空间 62 错误码，`core/conventions.py` 新建并接入 trace/log/REST/Mesh/quality/read/graph/proxy/health；gateway 全量 unittest exit 0、定向 17 tests OK、ruff format/check exit 0、`--check-contracts` ok、overfitting 0；utility 新建 `scripts/gen-conventions.py` 生成 `ProtocolConventions.swift`（修复 Swift 类型名 `Protocol` 需反引号转义），`check-contracts.py` 6 项通过、`gen-conventions.py --check` exit 0、`swift build` exit 0、`run-tests.sh` exit 0（203 Swift tests、overfitting 0）；漂移演练（conventions statuses 去掉 ok + http_status=999）check-contracts 报 2 条 violation exit 1、gen-conventions --check exit 1；宿主 `PythonDaemon.isHealthyBody` 与 `MeshClient` 已改用生成常量，其余域字符串随 P3/P6/P7 收敛。

- [x] P2 配置 schema 与死键清理（依赖：P1，规模：L）
  - [x] G：导出 `contracts/config.json`（键路径、类型、默认、env 映射、owner）
  - [x] G：自检所有 `config.raw`/`_YAML_FALLBACKS`/`yaml_value` 读取键均已登记，含 `search.*`
  - [x] U：`GatewayConfigWriter` 按 schema 写入/校验；`search` 段改由 `ConfigTypes.SearchConfig` 模型序列化，删除 `legacySearch()` 读取旧 `config.yaml`
  - [x] U：收敛 `runtime.selfManaged` 双轨：按 config schema 覆盖全量键后确定单一配置路径并修正过期注释（不当作死代码直接删）
  - [x] U：删除死键 `mcp.hotRetentionDays`、`mcp.archiveDays` 全链路与 i18n/检查命令/文档
  - [x] 验证：`cd U && bash scripts/run-tests.sh && bash scripts/e2e-settings.sh`
  - 用户检查门 C：config schema 100% 覆盖、死键归零、两个脚本通过
  - 证据（2026-12-21）：gateway 导出 `contracts/config.json`（361 键，owner shared/host/gateway，含 search.* 与全部 YAML 回退默认）并通过 `minod --check-config-schema`（AST 发现未登记键 0）；utility `scripts/gen-config-schema.py` 生成 `GatewayConfigSchema.swift`，`GatewayConfigWriter` 写前校验未知叶子路径并抛 `.unknownSchemaPaths`，删除 `activeConfigFile`/`legacySearch()`，search 改为模型序列化并合并保留网关未知键，删除 schema 未消费的 `summary.enabled/hour` 与 `graph.enabled` 写入；删除 `mcp.hotRetentionDays`/`mcp.archiveDays`/`runtime.selfManaged` 全链路（default-config/ConfigTypes/SettingsCatalog/表单/i18n/README）；移除 config-surface env 注入，统一 `agent-gateway.yaml` 单路径；`scripts/check-config-contract.py` 接入 e2e-settings 校验生成 72 个键均被 schema 覆盖。验证：gateway 全量 unittest 1399 OK、ruff/overfit/check-contracts 均 exit 0；utility `run-tests.sh` exit 0、`e2e-settings.sh`（RENDER=0）exit 0（coverage 127/127、roundtrip ok）。

- [x] P3 REST API 与 MCP 工具目录（依赖：P0、P1，规模：L）
  - [x] G：导出 `contracts/api.json`（路由、方法、请求/响应、引用全局错误码与信封）与 `contracts/tools.json`（工具名、schema、默认值）
  - [x] G：自检路由表与实际注册路由一致、工具 schema 与 handler 默认值同源、错误码均已在 `conventions.json` 注册
  - [x] U：`MCPClient`、`TokenProxyManager`、`SettingsOptions` 按契约校验
  - [x] 验证：`cd G && PYTHONPATH=src python -m unittest discover -s tests -t .`；`cd U && bash scripts/run-tests.sh`
  - 用户检查门 D：导出与校验通过，工具/路由/错误码差异为 0
  - 证据（2026-12-21）：gateway 导出 `contracts/api.json`（36 路由，引用 conventions 错误码/信封）与 `contracts/tools.json`（24 静态工具 + 动态技能工具 + arg_defaults），路由由 `server_rest_spec.py`/`proxy_routes_spec.py` 规格化生成并与真实路由表双向一致，默认值与 `arg_default` 同源测试；utility `scripts/gen-tool-catalog.py` 生成 `GatewayToolCatalog.swift`（`SettingsOptions.toolNames/toolDefaultArgs` 改由契约提供），`scripts/check-api-paths.py` 扫描 Swift 字面量路径确认全部在 api.json 中，`contract_checks.py` 校验 api/tools 契约（错误码注册、必需宿主路由、arg_defaults 与 input_schema）；gateway 全量 1399 OK、utility `run-tests.sh` exit 0（check-api-paths ok）。

- [x] P4 进程间与运行时协议（依赖：P3，规模：M）
  - [x] G：导出 `contracts/graph-protocol.json`、`contracts/runtime.json`；项目配置 schema 与 stateDir 规则入库
  - [x] G：`runtime/<service>.json` 结构与 health/就绪字段纳入 `runtime.json`
  - [x] U：`GraphProtocol.swift`、`ScannerConfig.swift`、`PortProbe.swift` 按契约校验与消费
  - [x] 清理 `.utility` 旧目录（`FileWatcher.swift:133`、`ScannerConfig.swift:43`、`G/services/graph/analysis.py:26`）与重复端口常量
  - [x] 评估开发态 sibling 源码树捷径：统一走 wheel/打包资源，或列入契约并标注仅开发
  - [x] 验证：`cd U && swift build && bash scripts/run-tests.sh`；`cd G && PYTHONPATH=src python -m unittest discover -s tests -t .`
  - 用户检查门 E：图协议/运行时启动检查与校验通过
  - 证据（2026-12-21）：gateway 导出 `contracts/graph-protocol.json`（JSONL 资源 ops/error_response/reason 码/项目 config schema/stateDir/数据库文件）与 `contracts/runtime.json`（runtime/<service>.json 字段、mcp 9001/proxy 8613、health 端点与状态字段），新增 graph `skipped_large` 并登记 conventions；utility `gen-graph-protocol.py` 生成 `GatewayGraphProtocol.swift` 接入 `GraphProtocol`/`ScannerConfig`（stateDir `.agent-gateway`），`gen-runtime-contract.py` 生成 `GatewayRuntimeContract.swift` 接入 `PythonDaemon`/`PortProbe`；`FileWatcher`/`ScannerConfig` 与 `.gitignore` 清理 `.utility`，gateway `analysis.py` SKIP_DIRS 与 `test_no_host_coupling` 白名单同步移除；开发态 sibling 源码树捷径保留 `PYTHONPATH` 并在 `PythonScriptRunner` 注释标注仅开发、`UTILITY_GATEWAY_USE_WHEEL=1` 切 wheel。验证：gateway 全量 1399 OK、ruff/overfit/check-contracts 均 exit 0；utility `run-tests.sh` exit 0（11 契约校验、生成器 --check、203 Swift tests、overfitting 0）、`swift build` exit 0。

- [x] P5 记忆生命周期、Qdrant 迁移与检索契约（依赖：P2，规模：L）
  - [x] G：导出 `contracts/memory.json`（状态机、processed 位、折叠层级、归档 collection 命名、生命周期/归档 REST 行为，错误码引用全局注册表）
  - [x] G：扩展 `data.json`：`schema_version`、迁移注册表、Qdrant 目录与 collection 身份（`mem0*`、`<hot>_archive`、`knowledge_base*`）及其 embedder 身份声明
  - [x] G：在 `services/memory/snapshot.py` 实现 Qdrant 快照导出/导入与校验，`server.py` 暴露进程内快照/恢复端点（处理本地独占锁），按 collection 分批写分片与清单、支持续跑
  - [x] G：暴露归档/整理/重放调度状态只读接口；导出 `retrieval_thresholds` schema 与 embedder 身份字段
  - [x] U：`ArchiveScope` 纳入 Qdrant 目录并校验快照清单；`SetupModel` 导入 Qdrant 并校验 collection/维度，不符拒绝并提示重建入口
  - [x] U：更新 `U/.claude/CLAUDE.md` 与架构文档，内部规则改为指向 G 契约（重复文本合并）
  - [x] 验证：`cd U && bash scripts/run-tests.sh`；`cd G && PYTHONPATH=src python -m unittest discover -s tests -t .`；迁移演练（导出/导入 Qdrant、缺目录拒绝、维度不符拒绝、锁冲突续跑）
  - 用户检查门 F：生命周期契约、Qdrant 快照迁移演练与接口校验通过
  - 证据（2026-12-21）：gateway 导出 `memory.json`/更新 `data.json`，`snapshot.py` 支持 CLI export/restore/validate、server 端点、空集合、锁冲突、续跑与 sha 校验；utility `MemorySnapshotService`/`MemorySnapshotValidator` 全链路接入归档导出/校验/恢复、Setup 延迟恢复与错误本地化；L2：`swift test` 228 tests、`check-contracts` 16 项、host+VM 合成 Qdrant 导出→导入→恢复点数一致；L3：VM `utility-env` 隔离 HOME 实测 CLI 归档快照导出、恢复、embedder mismatch 与 incomplete 拒绝（详见 `p9-evidence.md`）；gateway unittest 1439 OK。

- [x] P6 Token Proxy / 质量 / 摘要契约（依赖：P3，规模：L）
  - [x] G：导出 `contracts/proxy.json`、`contracts/quality.json`、`contracts/summarize.json`
  - [x] G：`quality.json` 包含错误码（引用全局注册表）、`CONTENT_CATEGORIES`、可接受 filter types 与响应结构
  - [x] G：`prompts.json` 增加内容哈希；摘要任务产物/退出/账本/死信结构纳入契约
  - [x] U：`TokenProxyManager`、RSS 质量请求与 `ConfigTypes.filterTypes`、摘要任务命令按契约校验
  - [x] 验证：`cd U && bash scripts/run-tests.sh && bash scripts/e2e-settings.sh`；`cd G && PYTHONPATH=src python -m unittest discover -s tests -t .`
  - 用户检查门 G：Proxy/质量/摘要契约与打包校验通过
  - 证据（2026-12-21）：gateway 导出 `proxy.json`/`quality.json`/`summarize.json`，`prompts.json` 带每文件 sha256；utility 生成 `GatewayDomainContracts.swift` 并接入 `TokenProxyManager`/`MCPClient`/`RSSQualitySelection`/`MCPProcessManager`，filterTypes 归一化与契约一致；L2：`check-contracts` 16 项、`gen-contracts --check` 7 生成器、`run-tests.sh` 全绿。

- [x] P7 Mesh / 提示词 / 调度可观测契约（依赖：P3、P4，规模：L）
  - [x] G：导出 `contracts/mesh.json`（服务卡/消息/状态/错误码/路由/inbox 布局，错误码引用全局注册表）
  - [x] G：提示词覆盖目录、reload、LLM 请求格式与 locales 语言清单纳入契约
  - [x] G：调度任务状态接口与 trace/日志字段契约（按全局协议）
  - [x] U：`MeshClient`、`MeshCard`、`PromptManager`、`TaskScheduler` 按契约校验/适配
  - [x] 验证：`cd U && swift build && bash scripts/run-tests.sh`；`cd G && PYTHONPATH=src python -m unittest discover -s tests -t .`
  - 用户检查门 H：Mesh 与提示词/调度校验通过
  - 证据（2026-12-21）：gateway 导出 `mesh.json`、prompts loader/folding/reload 与 `schedules` 字段；utility `GatewayMeshContract`/`GatewayPromptContract`/`GatewayMemoryContract` 消费，`TaskStatusSnapshot` 字段与 `schedule.task_fields` 对齐；L2：`run-tests.sh` 228 tests、契约 16 项、overfitting 0。

- [x] P8 零散逻辑按组合并（依赖：P4-P7，规模：L）
  - [x] 组 1 配置读取与默认值：G 统一 `core/config` 取值入口；U 统一配置投影/环境拼装入口
  - [x] 组 2 路径与运行时常量：路径/端口/服务名/health 收敛到各自 runtime 入口并由 `runtime.json` 校验
  - [x] 组 3 进程与服务管理：U `MCPProcessManager`/`TokenProxyManager`/`PythonDaemon`/`PortProbe` 与 G `core/daemon.py`/`cli/minod.py` 各收口单入口
  - [x] 组 4 枚举与错误码：G 各模块常量与 U 手写字符串统一由 `conventions.json` 与域契约导出/校验
  - [x] 组 5 调度任务：U 内部任务与 G 内部调度各自收敛到单调度模块，状态经契约接口暴露
  - [x] 组 6 日志与 trace：统一日志字段与 trace 传递入口（按全局协议）
  - [x] 组 7 契约生成与校验门禁：各自收口单 registry/单校验入口
  - [x] 组 8 传输客户端：请求构造、超时、错误映射按组收口（共享全局信封与错误码）
  - [x] 组 9 存储与归档：读写与快照入口按组收口，Qdrant 纳入契约
  - [x] 验证：每组先补回归测试再合并；`cd G && PYTHONPATH=src python -m unittest discover -s tests -t .`；`cd U && swift build && bash scripts/run-tests.sh`
  - 用户检查门 I：九组收口清单关闭、按组回归通过
  - 证据（2026-12-21）：九组落点见 `p8-consolidation.md`；L2：`bash scripts/run-tests.sh`（228 Swift tests、16 契约检查、7 生成器、overfitting 526 files 0 findings）、`bash scripts/e2e-settings.sh`、`bash scripts/e2e-isolated.sh` 均通过；Docker/VM 端到端见 P9 证据。

- [x] P9 三专项收口与全量回归（依赖：P8，规模：L）
  - [x] 重复合并清单逐项关闭（`check_overfitting` 非种子资产：两仓保留、同步规则与样例并记录差异；种子化另经 services 派发）
  - [x] 死代码/死架构最终扫描（未消费配置键、旧 `.utility`、旧兼容分支/注释、过时快照说明）并移入废纸篓
  - [x] 文档整理：两仓 CLAUDE/README/架构文档/契约与全局协议说明同步，过期段删除
  - [x] 全量回归：`cd G && ruff format --check src tests scripts && ruff check src tests scripts && PYTHONPATH=src python -m unittest discover -s tests -t .`；`cd U && bash scripts/run-tests.sh`；打包 L2 验证
  - [x] 列出 L3 待用户验证项
  - 用户检查门 J：总验收通过，待用户检查
  - 证据（2026-12-21）：gateway 回执最终 unittest 1439 OK（skipped=1）、ruff format/check 0、overfitting 507 files 0 findings、`--check-contracts`/`--check-config-schema`/隔离 `--check` 0、contracts 17 文件与导出字节一致；utility L1/L2：release build 0、`run-tests.sh` 全绿、`e2e-settings.sh`、`e2e-isolated.sh`、打包前契约/架构/i18n/overfitting 门禁全绿；L3：Lume VM `utility-env` 隔离 HOME 真 Qdrant 快照迁移往返 + 篡改拒绝（详见 `p9-evidence.md`）；未达 L3 项：GUI 首启导入向导交互、签名 DMG 打包与真实发版、真实模型 embedding/检索（无外部凭据）。

## 检查点汇总

- 检查门 A：P0 后
- 检查门 B：P1 后
- 检查门 C：P2 后
- 检查门 D：P3 后
- 检查门 E：P4 后
- 检查门 F：P5 后
- 检查门 G：P6 后
- 检查门 H：P7 后
- 检查门 I：P8 后
- 检查门 J：P9 后
