# 重复代码遗留收敛实施计划

**目标：** 收敛 2026-12-23 排查报告中剩余的行为分叉风险项与跨语言镜像项，外部行为、契约 JSON 与持久化格式不变。
**背景：** 前一轮 T1-T10 已收敛核心 10 组；剩余项中实体槽位冲突、配置转换、热冷镜像、Swift 进程与快照操作、两仓反过拟合脚本、LLM 稳定性与快照校验存在已分叉或易分叉风险。
**架构：** 先处理已有行为分叉风险（T1-T9），再处理跨语言镜像（T10-T11）；共享逻辑收敛到 core / 领域公共 helper / 契约生成，不新增开关与配置键。
**技术栈：** Python 3.12（unittest / mypy strict / ruff）；Swift / AppKit / SPM。
**计划状态：** 已批准（用户确定范围：先行为分叉风险、再跨语言镜像；UI/样板与测试夹具不做）
**依据：** `.agent/plans/archive/2026-12-23-duplicate-code-audit/report.md`；用户 2026-12-24 指令。

## 非目标

- 不做报告第 20（翻译/OCR 回调重载）、21（离屏 WebKit 加载器）、24（Swift 小函数族）、25（测试夹具）项（用户定）。
- 不改对外行为、契约字段内容、数据库 schema；不新增配置键（计划约束）。
- 不新增 `[String: Any]` / `JSONSerialization`；跨语言仍走契约与生成的 Swift 常量。

## 全局约束

- gateway 依赖方向 `core/ ← services/* ← services/mcp/`，`core` 不 import `services`。
- 修改前核对 `git status`；不提交、不推送、不部署，需用户明确授权。
- 验证：gateway `PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t .`、`ruff format --check`、`ruff check`、`.venv/bin/mypy`、契约检查；utility `swift build`、`bash scripts/run-tests.sh`、`bash scripts/e2e-settings.sh`（配置/契约相关改动）。
- 文件删除一律移入废纸篓；所有文件操作使用绝对路径。

## 复杂度追踪

无。

## 假设

- 假设 A：报告中的行号已随前几轮提交漂移，执行前按当前工作区重新定位。
- 假设 B：重复实现合并后必须保持现有测试与契约字节一致；发现契约变化即停下修正计划。
- 假设 C：两仓 `check-overfitting` 可合并为同一实现并按仓库特征自动选择 profile，不改变各自扫描结果。

## 取舍

| 决策 | 代价 | 什么证据会让我改主意 |
|---|---|---|
| 数值转换统一放 core 中性模块 | 多一个 core 文件或若干导出函数 | 架构测试或循环依赖禁止 |
| 热冷路径抽适配器而非重写 | 适配器参数比直写略多 | 适配器导致调用点难以阅读或行为变化 |
| 反过拟合脚本两仓同内容 + profile | 两仓仍各有一份文件副本 | 出现仓外共享依赖方案且 CI 可用 |
| LLM 词表与重试策略由 gateway 契约导出 Swift 常量 | 生成器与 Swift 常驻依赖增加 | 生成代码无法表达 Swift 约束或契约体积超限 |
| 快照 Swift 校验规则来自契约字段 | Swift 仍保留本地 manifest 预检逻辑 | CLI 可成为唯一校验路径且离线场景有明确结论 |

## 交付分档

| 阶段 | 范围 | 交付标准 |
|---|---|---|
| MVP | T1-T3 | gateway 记忆/配置/质量代理重复收敛，定向测试与静态检查通过 |
| 完整版 | T1-T9 | 行为分叉风险项全部收敛；两仓检查脚本合并；全量测试通过 |
| 增强 | T10-T11 | 跨语言镜像契约化，Swift 生成常量接入并验证 |

## 存储与迁移

本次不改持久化格式，不新增数据文件。

| 场景 | 行为 |
|---|---|
| 首次运行 | 不变 |
| 有旧格式数据 | 不变；脚本仍兼容旧可见列查询 |
| 数据文件解码失败 | 不变 |
| 旧版本程序写回 | 不变 |
| 旧版本读到新数据 | 不产生新数据格式 |

## 性能与资源预算

纯重构，不新增运行时资源上限；沿用现有配置与超时。

## 文件结构

| 文件 | 动作 | 职责 |
|---|---|---|
| `agent-gateway/src/agent_gateway/core/numbers.py` | 新建 | 数值转换/夹取公共函数 |
| `agent-gateway/src/agent_gateway/core/llm_contract.py` | 新建 | LLM 失败分类/重试词表唯一来源 |
| `agent-gateway/src/agent_gateway/services/memory/facts.py` | 修改 | 事实列合并与槽位冲突公共入口 |
| `agent-gateway/src/agent_gateway/services/memory/entities.py` | 修改 | 复用事实 helper，移除重复实现 |
| `agent-gateway/src/agent_gateway/services/memory/entity_merge.py` | 修改 | 复用事实 helper |
| `agent-gateway/scripts/reconcile_memory_facts.py` | 修改 | 复用槽位冲突 helper |
| `agent-gateway/src/agent_gateway/core/config.py` | 修改 | 数值读取与 proxy/memory 访问器去重 |
| `agent-gateway/src/agent_gateway/services/retrieval/arms/recall.py`、`rebuild.py`、`autocalibrate.py`、`services/memory/anchor_validation.py` | 修改 | 热冷/校验镜像收敛 |
| `agent-gateway/src/agent_gateway/services/quality/*`、`proxy/*` | 修改 | 质量与代理 helper 去重 |
| `agent-gateway/src/agent_gateway/services/graph/store.py`、`memory/network.py`、`memory/archive.py`、`summarize/storage.py`、`cli/*_contract.py` | 修改 | 成组重复收敛 |
| `utility/Sources/MCP/PythonDaemon.swift`、`MCPProcessManager.swift`、`TokenProxyManager.swift` | 修改 | 进程装配与校验链路收敛 |
| `utility/Sources/Core/Archive/MemorySnapshot.swift` | 修改 | CLI/server 快照操作成对收敛 |
| `utility/scripts/check-overfitting.py`、`agent-gateway/scripts/check_overfitting.py` | 修改 | 单实现 + 自动 profile |
| `agent-gateway/src/agent_gateway/core/observability.py`、`cli/contracts.py` | 修改 | LLM 词表与重试策略单源 |
| `utility/scripts/gen-domain-contracts.py`、`Sources/Core/LLM*`、`PromptManager.swift` | 修改 | 生成 LLM 常量并接入 |
| `agent-gateway/src/agent_gateway/cli/memory_contract.py`、`services/memory/snapshot.py` | 修改 | 快照校验规则导出契约 |
| `utility/scripts/gen-memory-contract.py`、`Sources/Core/Archive/MemorySnapshot.swift` | 修改 | Swift 校验规则使用契约常量 |

## 依赖图

```mermaid
flowchart TD
    T1 --> T2 --> T3 --> CA[检查点 A]
    T4 --> T5 --> T6 --> CB[检查点 B]
    T7 --> T8 --> T9 --> CC[检查点 C]
    T10 --> T11 --> CD[检查点 D]
    CA --> T4
    CB --> T7
    CC --> T10
```

## 任务

### 任务 1：事实列合并与槽位冲突收敛

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/memory/facts.py`
- 修改：`agent-gateway/src/agent_gateway/services/memory/entities.py`
- 修改：`agent-gateway/src/agent_gateway/services/memory/entity_merge.py`
- 修改：`agent-gateway/scripts/reconcile_memory_facts.py`
- 测试：`agent-gateway/tests/test_entities*.py`、`test_entity_merge*.py`、`test_stage4_review_fixes.py`

**接口**

- 产出：`facts.merge_fact_columns(base, incoming, *, prefer) -> tuple`
- 产出：`entities.resolve_slot_conflicts(connection, from_ids, now, *, close_reason, increment_contradicts, dry_run=False, schema_tolerant=False) -> int`
- 产出：`entities._reopen_meta_json(existing, evidence, now, dropped, columns=None) -> str`

**验收**

- [x] `_merge_fact_columns` / `_merge_v6_columns` 与 `_enforce_single_value_slots` / `_resolve_subject_conflicts` 不再有两份算法
- [x] 旧库缺列时 reconcile 脚本 dry-run 结果与原实现一致
- [x] 实体合并与事实写入的既有行为测试通过

**验证**

- 命令：`cd agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_stage4_review_fixes tests.test_entity_merge tests.test_entities -v`
- 期望：全部通过

**依赖 / 规模**：无 / M

### 任务 2：配置数值与访问器收敛

**文件**

- 新建：`agent-gateway/src/agent_gateway/core/numbers.py`
- 修改：`agent-gateway/src/agent_gateway/core/config.py`
- 修改：`core/settings.py`、`services/memory/forgetting.py`、`services/memory/strength.py`、`services/summarize/constants.py`、`services/retrieval/tuning.py`、`services/quality/config.py`、`services/mcp/server_rest.py`

**接口**

- 产出：`core.numbers.coerce_int/coerce_float/clamp_int/clamp_float/optional_int/optional_float`
- 产出：`core.config.cfg_int/cfg_float`

**验收**

- [x] `_cfg_int/_cfg_float/_raw_cfg_*` 剩余实现仅存在于 `core/numbers.py` 与被调用的 `core.config` 包装
- [x] 代理文本与 memory 上限访问器经公共 helper 读取
- [x] 各配置解析测试与契约配置 schema 检查通过

**验证**

- 命令：`cd agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t .`
- 期望：全部通过（skipped 允许）

**依赖 / 规模**：T1 / M

### 任务 3：质量与代理 helper 收敛

**文件**

- 修改：`services/quality/service.py`、`services/quality/store.py`、`services/quality/config.py`、`services/quality/engines.py`、`services/mcp/server_rest.py`
- 修改：`services/proxy/proxy_normalize.py`、`proxy_output_filter.py`、`proxy_tool_output_dedup.py`、`proxy_client.py`、`proxy_claude_classifier.py`
- 测试：`tests/test_quality*.py`、`tests/test_proxy*.py`

**接口**

- 产出：`quality.store.status_of(result) -> str`（service 复用）
- 产出：`quality.config.normalize_filter_types(value) -> tuple[str, ...]`
- 产出：`proxy_normalize.content_text(content, *, separator="\n") -> str | None`、`content_text_or_empty`、`set_content_text(container, text)`、`parse_client_json(raw, *, invalid_event, warn)`

**验收**

- [x] 质量状态、过滤类型、文本块读写与 JSON 回退各只有一份实现
- [x] server_rest 过滤类型按契约规范化（折叠空白、去重、保序）
- [x] 代理与质量测试通过

**验证**

- 命令：`cd agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_quality_proxy -v`（若无该模块则用 discover 过滤）
- 期望：相关测试通过

**依赖 / 规模**：T2 / M

### 任务 4：热冷镜像路径与锚点校验收敛

**文件**

- 修改：`services/retrieval/arms/recall.py`、`services/retrieval/rebuild.py`、`services/retrieval/autocalibrate.py`、`services/memory/anchor_validation.py`
- 测试：`tests/test_recall*.py`、`tests/test_anchor_validation.py`、检索相关测试

**接口**

- 产出：`recall._expand_layer(...)` 共享循环；`validate_sync/validate_async` 共用解析汇总 helper

**验收**

- [x] `_expand_hot`/`_expand_cold` 共用同一循环与过滤骨架
- [x] 冷热重建共用临时集合创建/滚动/嵌入/替换/清理骨架
- [x] 锚点校验同步异步共用分块解析汇总逻辑

**验证**

- 命令：`cd agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_anchor_validation tests.test_recall -v`
- 期望：全部通过

**依赖 / 规模**：T3 / M

### 任务 5：服务层成组重复收敛

**文件**

- 修改：`services/graph/store.py`、`services/memory/network.py`、`services/memory/archive.py`、`services/summarize/storage.py`、`services/memory/entity_merge.py`
- 测试：对应 `tests/test_graph*`、`test_memory_archive*`、`test_summarize*`、`test_entity_merge*`

**验收**

- [x] 图替换的 files/symbols/edges/unresolved 写入共用 helper
- [x] 神经元 upsert/ensure 共用列与值构造
- [x] 归档读取/存在性判断复用公共 helper；账本读写与实体合并记录复用公共骨架

**验证**

- 命令：`cd agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t . -p 'test_*'`
- 期望：全部通过

**依赖 / 规模**：T4 / L

### 任务 6：契约脚本与通用解析辅助收敛

**文件**

- 修改：`cli/mesh_contract.py`、`cli/proxy_contract.py`、`cli/quality_contract.py`、`cli/summarize_contract.py`、`cli/memory_contract.py`
- 修改：`services/memory/entity_merge.py`、`scripts/reconcile_memory_facts.py`、其它引用 JSON 字典兜底/ISO 解析的模块

**接口**

- 产出：`cli/contracts.py` 的 `config_ref(path, *, include_proxy_fields)` 或 `core/config_schema.config_ref`

**验收**

- [x] 五个契约模块配置引用统一从同一函数生成，导出 JSON 字节不变
- [x] JSON 字典兜底与 ISO 时间解析不再在多个模块各自实现

**验证**

- 命令：`cd agent-gateway && PYTHONPATH=src .venv/bin/python -m agent_gateway.cli.contracts --check-contracts`
- 期望：契约全部一致

**依赖 / 规模**：T5 / M

### 任务 7：Swift 进程管理器与快照操作收敛

**文件**

- 修改：`utility/Sources/MCP/PythonDaemon.swift`、`MCPProcessManager.swift`、`TokenProxyManager.swift`
- 修改：`utility/Sources/Core/Archive/MemorySnapshot.swift`
- 测试：`Tests/UtilityTests/*`

**接口**

- 产出：`PythonDaemon.Config.make(entry:port:service:readySignals:environment:logTag:maxRestarts:restartDelaySec:)` 与统一回调装配
- 产出：`TokenProxyManager.readyDaemon(...)`
- 产出：`MemorySnapshotService.runSnapshotCLI(...)` 与 `postSnapshotServer(...)`

**验收**

- [x] 两个 Manager 的 daemon 装配与 start/forceRestart 校验链路各只有一处
- [x] 快照 CLI 与 server 的 export/restore 分别共用单一路径
- [x] `swift build` 与 Swift 测试通过

**验证**

- 命令：`cd utility && swift build && swift test --filter MemorySnapshotTests`
- 期望：构建成功、测试通过

**依赖 / 规模**：T6 / M

### 任务 8：两仓反过拟合脚本合并

**文件**

- 修改：`utility/scripts/check-overfitting.py`
- 修改：`agent-gateway/scripts/check_overfitting.py`
- 测试：两仓现有过拟合门禁运行

**接口**

- 产出：同一文件内容，按仓库 marker（`Package.swift` / `pyproject.toml`）自动选择 profile（正则、历史路径、白名单、环境变量名）

**验收**

- [x] 两文件内容逐字节一致（仅文件名不同）
- [x] 两仓扫描结果与合并前各自结果一致（0 findings / 原计数一致）
- [x] 两仓门禁通过

**验证**

- 命令：`cd utility && python3 scripts/check-overfitting.py && cd ../agent-gateway && python3 scripts/check_overfitting.py`
- 期望：两仓退出码 0

**依赖 / 规模**：T7 / S

### 任务 9：LLM 跨语言契约单源

**文件**

- 新建：`agent-gateway/src/agent_gateway/core/llm_contract.py`
- 修改：`agent-gateway/src/agent_gateway/llm/client.py`、`core/observability.py`、`cli/contracts.py`
- 修改：`utility/scripts/gen-domain-contracts.py`、`Sources/Core/GatewayDomainContracts.swift`（生成）、`Sources/Core/LLMCallPolicy.swift`、`Sources/Core/PromptManager.swift`

**接口**

- 产出：契约 `prompts.json.llm` 含 retry 常量、重试词表、HTTP 状态分类表、系统提示词折叠格式；`gen-domain-contracts.py` 生成 `GatewayPromptContract.llm*` 常量
- Swift `LLMFailureKind.isRetryable` 与 `from(httpStatus:)`、`LLMRetryPolicy` 常量、`composeUserPrompt` 模板全部读生成常量

**验收**

- [x] `observability.py` 不再手写 LLM 失败词表，改从 `core.llm_contract` 派生
- [x] Swift 重试判定/状态分类/策略常量/提示词折叠模板均由生成常量驱动
- [x] gateway 契约检查与 utility Swift 契约测试通过

**验证**

- 命令：`cd agent-gateway && PYTHONPATH=src .venv/bin/python -m agent_gateway.cli.contracts --check-contracts`；`cd utility && python3 scripts/gen-contracts.py --check && bash scripts/run-tests.sh`
- 期望：通过

**依赖 / 规模**：T8 / M

### 任务 10：快照校验跨语言规则契约化

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/memory/snapshot.py`、`cli/memory_contract.py`
- 修改：`utility/scripts/gen-memory-contract.py`、`Sources/Core/GatewayMemoryContract.swift`（生成）、`Sources/Core/Archive/MemorySnapshot.swift`
- 测试：`utility/Tests/UtilityTests/MemorySnapshotTests.swift`、gateway `tests/test_memory_snapshot.py`

**接口**

- 产出：`memory.json` 导出 `collection_required_fields`、`shard_required_fields`、`top_shard_required_fields`、`vector_config_kinds` 等主机校验字段；Swift 校验器引用生成常量并对齐 Python manifest 结构检查（collection status、shard 字段类型、cursor 等）
- Swift 在 gateway CLI 可用时调用 `memorySnapshot validate` 作为权威深校验，错误码映射沿用 `mapped(code:detail:)`；CLI 不可用时保留契约驱动的 manifest 预检

**验收**

- [x] Swift 校验器不义手写字段清单，全部来自生成契约
- [x] Snapshort manifest 结构拒绝集与 Python 一致（新增用例覆盖 collection status/shard 字段）
- [x] gateway 契约与 utility Swift 测试通过

**验证**

- 命令：`cd agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest tests.test_memory_snapshot -v`；`cd utility && python3 scripts/gen-memory-contract.py --check && swift test --filter MemorySnapshotTests`
- 期望：通过

**依赖 / 规模**：T9 / M

## 检查点

### 检查点 A（任务 1-3 后）

- [x] gateway 定向测试与全量测试通过
- [x] ruff / mypy 通过

### 检查点 B（任务 4-6 后）

- [x] gateway 全量测试、契约检查、过拟合门禁通过

### 检查点 C（任务 7-8 后）

- [x] utility `swift build`、`run-tests.sh` 通过；两仓过拟合门禁通过

### 检查点 D（任务 9-10 后）

- [x] 两仓契约检查、生成检查、全量测试通过

## 未覆盖输入类

| 输入或条件 | 期望行为 | 对应测试任务 |
|---|---|---|
| 旧库缺 slot/functional 列 | 冲突判定回退空列不报错 | T1 |
| 非法配置字符串/NaN/Inf | 回退默认值或被夹取 | T2 |
| 代理 content 为字符串/文本块/空列表 | 读取与替换保持既有语义 | T3 |
| 空快照目录/缺 manifest/分片字段缺失 | 返回对应快照错误码 | T10 |

## 风险与回滚

| 风险 | 影响 | 缓解 | 回滚 |
|---|---|---|---|
| 合并语义差异被误改 | 事实列值变化 | 逐策略实现并保留单测 | `git checkout -- <file>` 恢复被改文件，判据为对应测试失败 |
| 生成器改变契约字节 | 两仓契约不一致 | 改后立即跑 `--check-contracts` 与 `gen-contracts.py --check` | 恢复契约与生成器文件，判据为检查失败 |
| Swift 生成常量不可编译 | 构建失败 | 先改生成器再 `swift build` | 恢复 `Sources/Core/GatewayDomainContracts.swift` 与调用点 |

## 开放问题

- 无。

## 批准记录

- 状态：已批准
- 批准人：用户（2026-12-24 指令：先处理已有行为分叉风险的、再处理跨语言镜像类；UI/样板与测试夹具类不做）
- 批准时间：2026-12-24
