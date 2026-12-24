# 阶段 5：跨仓同步与文档收敛 实施计划

**目标：** 用生成与门禁替代提示词分组、契约数量、文档计数的人工同步，并把重复的规则/过程性文档收敛到权威来源而不丢失不变量。
**背景：** 锚点摘要改动中已发生三次同步漏改：utility `contract_checks.py:68` 手写 `EXPECTED_RUNTIME` 漏 `memory_anchor`、`PromptCatalogTests.swift:13` 手写分组列表、`llm-and-prompts.md:33` 仍写“24 个模板”；`CLAUDE.md` 202 行且记忆锚点单条超长，规则与架构文档大量重复字段/历史细节。
**架构：** gateway 导出提示词分组元数据（order/runtime），utility 生成 Swift 分组声明并删除手写常量；新增文档计数门禁读取契约校验所有计数与 schema 版本；`CLAUDE.md` 只保留不变量与链接，过程细节迁入架构文档/决策记录并做逐条映射；最终跑双仓全量门禁与隔离 L3 回归。
**技术栈：** Python 3.12 校验脚本、Swift 生成源、JSON 契约。
**计划状态：** 已完成（2026-12-24）
**依据：** 总纲 `../plan.md`；`agent-gateway/src/agent_gateway/core/prompt_catalog.py:14-21`、`contracts/prompts.json`（25 prompts/6 groups）；`utility/scripts/contract_checks.py:68-74`、`Sources/Core/PromptCatalog.swift:73-80`、`Tests/UtilityTests/PromptCatalogTests.swift:11-14`、`.claude/docs/architecture/llm-and-prompts.md:33`、`.claude/CLAUDE.md:202 行`。

## 非目标

- 不改变提示词内容、分组归属或用户可见设置页分区名称。
- 不合并 `agent-gateway` 与 `utility` 仓库，不改变协议所有权方向。
- 不删除用户可见行为说明，不重写全部架构文档。
- 不自动修改契约源文件；门禁只报告漂移。

## 全局约束

- `contracts/prompts.json` 新增 `group_metadata` 属于 additive 契约字段，必须由 gateway 导出、utility 同步副本并重新生成 Swift。
- 生成文件禁止手改；utility `gen-contracts.py --check` 必须覆盖新生成器。
- 文档减重必须提供旧→新映射清单，review 逐项确认不变量保留。
- 阶段末必须执行 `code_review` 与隔离 L3 全链路回归。

## 复杂度追踪

无。

## 假设

- 分组 order/runtime 是提示词产品元数据，可在 gateway `prompt_catalog.py` 定义为唯一来源并导出；utility 设置页仍消费 Swift `PromptGroup` 类型。
- 文档计数门禁只校验明确声明的模式（prompts/groups/schema version 等），不试图理解自然语言；可把目标文件列表写死在脚本并配 fixture 测试。
- `.claude/CLAUDE.md` 缩减目标 ≤160 行且不丢失任何现有不变量条目；若某些不变量无法外移（硬性每次改动要求），保留精简表述。

## 取舍

| 决策 | 代价 | 什么证据会让我改主意 |
|---|---|---|
| gateway 导出 `group_metadata` 并生成 Swift 分组 | 契约多一个字段、utility 多一个生成器 | 若 `prompts.json` 被设计为纯提示词清单，改放 `conventions.json` 并在 utility 生成 |
| 文档计数用脚本扫描目标文件 | 新增文档写法约束，可能误报 | 若误报维护成本高，改为文档中的显式受管区块由脚本生成 |
| 过程性内容迁入架构文档/决策记录 | 文档总行数未减少，但入口文档变薄 | 若架构文档继续膨胀，下一轮再按主题拆分子文档 |

## 交付分档

| 阶段 | 范围 | 交付标准 |
|---|---|---|
| MVP | T1 | 分组元数据由契约生成，手写分组列表删除 |
| 完整版 | T1-T3 | 文档计数门禁与 `CLAUDE.md` 去重完成 |
| 增强 | T4-T5 | 同步清单、review 与隔离 L3 全链路回归 |

## 存储与迁移

| 场景 | 行为 |
|---|---|
| 首次运行 | 无新持久化数据；`prompts.json` 仅新增 `group_metadata` 字段 |
| 有旧格式数据 | 不涉及用户数据 |
| 数据文件解码失败 | 提示词契约解析失败时按既有门禁报错 |
| 旧版本程序写回 | 不涉及持久化 |
| 旧版本读到新数据 | `group_metadata` 为 additive 字段；旧 utility 忽略未知字段，若未知字段严格校验则同版本发布 |

## 性能与资源预算

| 项 | 上限 | 超限行为 | 超限后续跑与完整性 | 验收基线 |
|---|---|---|---|---|
| 文档计数门禁 | 扫描 ≤ 30 个 md 文件，≤ 200 ms | 报告漂移文件/行号并以非零退出 | 修复后重跑 | `run-tests.sh` 中耗时记录 |
| 分组生成器 | 一个生成器，无网络/无 SQL | 失败即非零退出 | 修复源后重跑 | `gen-contracts.py --check` |
| 隔离 L3 全链路 | 复用阶段 1-4 脚本，单次 ≤ 120 s | 超时终止并保留临时日志路径 | 清理后重跑 | 脚本退出码 0 |

## 文件结构

| 文件 | 动作 | 职责 |
|---|---|---|
| `agent-gateway/src/agent_gateway/core/prompt_catalog.py` | 修改 | 定义并导出分组元数据 |
| `agent-gateway/src/agent_gateway/cli/contracts.py` | 修改 | `prompts_contract()` 增加 `group_metadata` |
| `utility/Sources/Gateway/prompts.json` | 同步 | 契约副本 |
| `utility/scripts/gen-prompt-groups.py` | 新建 | 生成 Swift 分组元数据 |
| `utility/Sources/Core/PromptGroups.generated.swift` | 新建/生成 | 生成的分组声明 |
| `utility/Sources/Core/PromptCatalog.swift` | 修改 | `knownGroups` 使用生成值 |
| `utility/scripts/contract_checks.py` | 修改 | 从契约读取分组 runtime/order 校验 |
| `utility/scripts/check-doc-contracts.py` | 新建 | 文档计数/schema 版本门禁 |
| `utility/scripts/run-tests.sh` | 修改 | 接入新门禁 |
| `utility/.claude/CLAUDE.md`、README 双语、架构文档 | 修改 | 去重并保留不变量链接 |
| `utility/.agent/plans/archive/2026-12-23-architecture-convergence/stages/05-sync-docs-convergence/docs-map.md` | 新建 | 旧条目→新位置映射清单 |

## 依赖图

```mermaid
flowchart TD
    T1[分组元数据导出与 Swift 生成] --> T2[文档计数与 schema 门禁]
    T1 --> T3[CLAUDE 与架构文档去重]
    T2 --> T4[同步清单与最终全量门禁]
    T3 --> T4
    T4 --> T5[review 与隔离 L3 全链路回归]
```

## 任务

### 任务 T1：分组元数据单一来源与 Swift 生成

**文件**

- 修改：`agent-gateway/src/agent_gateway/core/prompt_catalog.py`、`src/agent_gateway/cli/contracts.py`、`contracts/prompts.json`
- 修改/新建：`utility/scripts/gen-contracts.py`、`utility/scripts/gen-prompt-groups.py`、`utility/Sources/Core/PromptGroups.generated.swift`、`Sources/Core/PromptCatalog.swift`、`scripts/contract_checks.py`、`Tests/UtilityTests/PromptCatalogTests.swift`

**接口**

- 消费：`PROMPT_GROUPS`、各组 prompt front-matter `group`
- 产出：
  - gateway `PROMPT_GROUP_SPECS: tuple[dict[str, Any], ...]`，每项 `{"id": str, "order": int, "runtime": "swift"|"gateway"}`；`prompts_contract()["group_metadata"]` 输出该列表
  - utility 生成 `enum PromptGroupsGenerated { static let groups: [PromptGroup] = [...] }`
  - `contract_checks.py` 的期望 runtime/order 从 `contracts/prompts.json.group_metadata` 读取，不再手写 `EXPECTED_RUNTIME`

**验收**

- [x] gateway 导出后 `contracts/prompts.json` 含 6 组 `group_metadata` 且与 prompt `group` 集合一致
- [x] utility `PromptCatalog.knownGroups` 来自生成文件；新增分组只需改 gateway 定义并重导
- [x] `contract_checks.py` 无硬编码分组 runtime 字典

**验证**

- 命令：gateway `PYTHONPATH=src .venv/bin/agent-gateway --export-contracts`、`PYTHONPATH=src .venv/bin/python -m unittest tests.test_prompt_contracts tests.test_extended_contracts tests.test_contracts_sync -v`；utility `python3 scripts/gen-contracts.py --check`、`python3 scripts/check-contracts.py`、`python3 scripts/check-prompts-contract.py`、`bash scripts/run-tests.sh`
- 期望：全部 PASS

**依赖 / 规模**：无 / M

- [x] 步骤 1：在 gateway 定义分组元数据并写导出断言测试
- [x] 步骤 2：导出契约并同步 utility 副本
- [x] 步骤 3：新增生成器、替换 `knownGroups` 与测试断言
- [x] 步骤 4：运行双仓契约与 Swift 测试确认通过

### 任务 T2：文档计数与 schema 版本门禁

**文件**

- 新建：`utility/scripts/check-doc-contracts.py`、`utility/scripts/test_check_doc_contracts.py`（或现有脚本测试布局）
- 修改：`utility/scripts/run-tests.sh`、`utility/README.md`、`README.zh.md`、`.claude/CLAUDE.md`、`.claude/docs/architecture/{llm-and-prompts,contracts,memory-brain}.md` 中漂移计数

**接口**

- 消费：`contracts/prompts.json`（prompt 数、group 数、group_metadata）、`contracts/memory.json`/`data.json`（schema 版本、契约数/生成器数）
- 产出：CLI `check-doc-contracts.py` 扫描受管文件列表并输出 `path:line` 漂移；退出码 0/1

**验收**

- [x] 当前漂移文档已修正，门禁通过
- [x] 构造旧计数（24 prompts/5 groups）fixture 时门禁失败并给出行号
- [x] `run-tests.sh` 接入后全量通过

**验证**

- 命令：`python3 scripts/check-doc-contracts.py`、`bash scripts/run-tests.sh`
- 期望：PASS

**依赖 / 规模**：T1 / M

- [x] 步骤 1：列受管文件与可识别计数模式，写失败 fixture 测试
- [x] 步骤 2：实现扫描与报告，修正现有文档计数
- [x] 步骤 3：接入 `run-tests.sh` 并运行
- [x] 步骤 4：记录扫描耗时

### 任务 T3：`CLAUDE.md` 与架构文档去重

**文件**

- 修改：`utility/.claude/CLAUDE.md`、`.claude/docs/architecture/memory-brain.md`、`llm-and-prompts.md`、`contracts.md`
- 新建：阶段目录 `docs-map.md`（旧条目→新位置映射）

**接口**

- 消费：现有规则与架构文档
- 产出：入口文档保留必须每次遵守的不变量与链接；过程性细节在架构文档/决策记录；映射表覆盖全部被移动/改写的条目

**验收**

- [x] `.claude/CLAUDE.md` 行数 ≤160 且 review 确认无既有不变量丢失
- [x] 重复的完整字段列表/历史过程描述已删除或改为链接
- [x] 双语文档描述一致，无真实私人信息与过拟合样例

**验证**

- 命令：`python3 scripts/check-doc-contracts.py`、`python3 scripts/check-overfitting.py`、review 逐条核对 `docs-map.md`
- 期望：PASS，映射表无未处理条目

**依赖 / 规模**：T1 / M

- [x] 步骤 1：导出旧条目标题/编号形成清单
- [x] 步骤 2：决定每条去向并写入 `docs-map.md`
- [x] 步骤 3：执行精简与链接替换，更新架构文档缺失细节
- [x] 步骤 4：review 核对映射表并运行校验

### 任务 T4：双仓同步清单与最终全量门禁

**文件**

- 修改：`utility/.claude/docs/architecture/contracts.md`（契约数 17、生成器数 8）、`README*.md`、`agent-gateway/README*.md`、`CLAUDE.md` 对应计数
- 门禁：gateway `contracts` 导出校验、`check_overfitting.py`；utility `gen-contracts.py --check`、`check-contracts.py`、`check-prompts-contract.py`、`gen-l10n.py --check`、`run-tests.sh`、`e2e-settings.sh`

**接口**

- 消费：阶段 1-5 全部产出
- 产出：同步后的双仓文档与脚本门禁结果

**验收**

- [x] 双仓所有门禁命令退出码 0
- [x] 契约/生成器/提示词分组数量在所有受管文档一致
- [x] 无手改生成文件

**验证**

- 命令：总纲全局约束列出的全部 gateway 与 utility 命令
- 期望：全部 PASS

**依赖 / 规模**：T2、T3 / M

- [x] 步骤 1：按阶段 4 契约结果更新数量与清单
- [x] 步骤 2：运行双仓全量门禁并修复失败
- [x] 步骤 3：检查 diff 无生成文件手改/无私人信息
- [x] 步骤 4：记录各命令退出码

### 任务 T5：阶段 review 与隔离 L3 全链路回归

**文件**

- 修改：review 发现文件、阶段计划与状态记录
- 验证脚本：复用阶段 1-4 的隔离脚本（临时目录，不提交）

**接口**

- 消费：全部阶段产出、真实 MCP server、临时 HOME/端口/合成 v10 库、mock LLM
- 产出：review 结论与 L3 全链路回归记录

**验收**

- [x] `code_review` 结论完成并修复，所有门禁重跑通过
- [x] 隔离 L3：迁移、关联画像、摘要缓存/刷新、工具调用、状态接口、日志契约解析、优雅退出全部通过
- [x] 生产数据与配置未被修改

**验证**

- 命令：双仓全量门禁 + 隔离全链路脚本
- 期望：`ok: true`，退出码 0

**依赖 / 规模**：T4 / M

- [x] 步骤 1：执行 review 并逐条验证
- [x] 步骤 2：修复并补测试
- [x] 步骤 3：运行双仓全量门禁
- [x] 步骤 4：运行隔离 L3 全链路并记录结果

## 检查点

### 检查点 E（T1-T4 后）

- [x] 分组元数据生成与文档门禁通过
- [x] `CLAUDE.md` 去重且映射表完整
- [x] 双仓全量门禁通过

### 检查点 E2（T5 后）

- [x] review 完成
- [x] 隔离 L3 全链路通过
- [x] 阶段计划勾选与验证记录完成

## 未覆盖输入类

| 输入或条件 | 期望行为 | 对应测试任务 |
|---|---|---|
| 新增提示词分组但忘改 utility | `gen-contracts.py --check` 与 `contract_checks` 失败 | T1 |
| 文档写错提示词数量 | `check-doc-contracts.py` 输出行号并失败 | T2 |
| 生成 Swift 文件被手改 | `--check` 失败并提示重生成 | T1/T4 |
| 文档减重误删不变量 | review 对照 `docs-map.md` 阻断 | T3 |

## 风险与回滚

| 风险 | 影响 | 缓解 | 回滚 |
|---|---|---|---|
| `group_metadata` 契约字段破坏旧校验 | utility 启动/校验失败 | additive 字段 + 同版本同步 + 全量 `run-tests` | 回滚 `prompts_contract` 与 utility 生成器/副本，恢复手写 `knownGroups` 提交点 |
| 文档计数门禁误报 | CI/本地测试失败 | 明确受管文件与模式，fixture 覆盖；先修正现有漂移 | 从 `run-tests.sh` 移除该步并保留脚本 |
| 文档精简丢失关键规则 | 维护行为偏离 | `docs-map.md` 逐条映射 + review 检查 + 旧文从版本库恢复 | 恢复对应文档文件的上一提交版本 |

## 开放问题

- 无。

## 批准记录

- 状态：已批准并完成（2026-12-24，阶段 5）
- 批准人：用户
- 批准时间：2026-12-24（UTC+8；用户指令“同步文档契约，全部提交推送，阶段 5”）

## 验证记录

- 实现：gateway `prompt_catalog.py` 新增 `PROMPT_GROUP_SPECS` 与 `_validate_group_specs()`，`prompts_contract()`/`cli/contracts.py` 导出 6 组 `group_metadata`（id/order/runtime）；导出 `contracts/prompts.json` 并同步 utility 副本。utility 新增 `scripts/gen-prompt-groups.py` 生成 `Sources/Core/PromptGroups.generated.swift`，`PromptCatalog.knownGroups` 引用生成值；`gen-contracts.py` 注册为第 8 个生成器；`contract_checks.check_prompts` 从契约读取 groups/group_metadata、逐行解析生成文件并校验 `PromptCatalog.swift` 引用，删除 `EXPECTED_RUNTIME`。
- 文档门禁：新增 `scripts/check-doc-contracts.py`（受管 23 个 md，6 类检查：提示词/分组/契约/生成器计数、memory schema 版本、observability 渠道数）与 `scripts/test-check-doc-contracts.py`（4 tests），接入 `run-tests.sh`；`run-tests.sh` 实测 `[doc-contracts] ok (23 files, 6 checks, 26.1 ms)`。修正生成器数 7→8 的 5 处文档漂移。
- 文档收敛：`.claude/CLAUDE.md` 202→139 行；新增 `docs-map.md` 逐条映射；`memory-brain.md` 补 v6→v7/v7→v8 迁移、`pre-v7`/`pre-v8` 备份、`idx_edges_fact_anchor`、`functional` 单值槽、`unjudged_count`、摘要不注入 recall；`llm-and-prompts.md` 补翻译思考/重试与 `context` 规则；`mcp-server.md` 补 `node_meta` 白名单与渲染兜底；`portability.md` 补 `MemorySnapshotValidator`；`agent-mesh.md` 补两步 `Enter`；`workspace.md` 补损坏隔离与轮询；`token-proxy.md` 补 `STOP_REASON_MAP_REVERSE`/`PROVIDER_PATH_MAP`；双语文档与 gateway README/CLAUDE/contracts.md 同步 `group_metadata`。
- 最终门禁：gateway 全量 1660 tests OK（skipped=1）、ruff format/check、mypy 368 source files Success、`check_overfitting.py` 550 files 0 findings、`agent-gateway --check-contracts` ok；utility `run-tests.sh` 267 Swift tests 0 failures 9/9 checks（含 17 契约、8 生成器、文档门禁、dynamic access、overfitting 563 files 0 findings）、`check-prompts-contract.py` 25 prompts/6 groups、`gen-l10n.py --check` 728 keys、`check-gateway-entries.py` 5 entries、`check-data-contract.py` 13 files、`e2e-settings.sh` coverage 125/125/roundtrip ok/14 分类/生产配置哈希未变。
- 独立 review：新上下文只读审查发现 1 阻断（v7/v8 迁移与 pre-v7/pre-v8 备份不变量丢失）+ 1 应修（摘要不注入 recall 丢失）+ 3 建议（docs-map 落点、文档门禁覆盖、group_metadata 校验）；全部修复并补测试/文档，定向复核确认“所有发现已关闭，可合并”。
- 隔离 L3（临时 HOME/端口 + mock LLM，脚本不提交）：阶段 3 脚本通过（200 锚点/500 事实，anchor_list 37.1ms、anchor_get 9.6ms、状态接口 12.4ms、访问刷新 1 次 LLM、SIGTERM 130.9ms rc=-15）；阶段 4 脚本全渠道日志解析通过（server 2、llm_client 2、token_proxy 6、quality 1、graph 4、summarize_error 1、retrieval_trace 1）；阶段 5 脚本通过（v9→v10 迁移生成 `memory_graph.pre-v10-*.sqlite`、`anchor_get` 缓存摘要与 `related_profiles` 2 跳、迁移后状态接口、优雅退出 126.6ms rc=-15）；3 脚本顺序总计 7.95s（≤120s），临时环境已清理。
- 验证边界：未触碰生产配置/数据库；阶段 5 已提交并推送 origin/master（utility 2f14a9b、agent-gateway 32ec189）；L3 使用合成数据与 mock LLM。
