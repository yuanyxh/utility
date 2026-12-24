# 研究与资产盘点

查询时间：2026-10-29（本机命令与仓库事实，未做网络检索）
查询日期：2026-10-29

## 版本基线

| 依赖 | 声明 | 来源 | 采纳理由 |
| --- | --- | --- | --- |
| SwiftPM tools | 5.9 | `Package.swift:1` | 既有事实，不改动 |
| macOS 部署目标 | 14.0 | `Package.swift:6` | 既有事实 |
| Yams | from 5.1.0 | `Package.swift:8` | 配置 YAML 解析 |
| GRDB.swift | from 7.0.0 | `Package.swift:9` | SQLite 本地存储 |
| swift-argument-parser | from 1.5.0 | `Package.swift:10` | CLI 子命令 |
| SwiftTerm | from 1.99.1 | `Package.swift:11` | 终端视图 |
| tmux | 3.8 | `tmux -V` | 终端后端唯一依赖 |
| Swift | 6.4 | `swift --version` | 本机工具链 |

## 实践清单

| 实践 | 采纳 | 映射 |
| --- | --- | --- |
| 构建门 `swift build` | 采纳 | `verify.build`，CI 缺失时的唯一编译门 |
| 本地验证 `scripts/run-tests.sh` | 采纳 | `verify.test`（examples parity、i18n 契约、gateway entries） |
| 打包 `scripts/package-utility.sh` | 采纳 | `verify.run`，产物装到 `/Applications` |
| 格式化 | 采纳 | `xcrun swift-format`（Xcode 27 内置），配置见 `.swift-format` |
| 静态检查 | 拒绝 | swiftlint 未安装，`swift-format lint` 作为最低门 |
| 远程 CI | 拒绝 | 仓库无 workflow；本地验证替代 |
| 证据分级（TST-07） | 采纳 | 写入 `.agent/rules/testing.md` 与 `lessons.md` |

## Agent 资产盘点

| 资产 | 位置 | 结论 |
| --- | --- | --- |
| 启动契约 | `CLAUDE.md` | 已存在且内容完整，**不覆盖**；仅追加基座索引 |
| 项目规则 | `.claude/rules/*.md`（code-language、internal-task-registration、no-personal-path-fallbacks、verification-before-completion） | 采纳，保留原样；与种子 testing/engineering 规则互补 |
| 技能 | 无 | 本次生成 `build` / `hunt` / `review` / `learn` / `upgrade` |
| 记忆 | 外部 demo-mcp MCP | 采纳为辅助；`.agent/` 文件保证无 MCP 时可恢复 |
| 待生长 | UI 自动化入口、格式化工具、CI | 上下文未定，登记不生成 |

## 与种子默认值的差异

| 项 | 种子默认 | 项目取值 | 理由 |
| --- | --- | --- | --- |
| `quality.test_level` | standard | basic | 无单测 target，以脚本化 SMOKE 为主 |
| `delivery.ci` | github-actions（按 repo_host） | none | 本机私有仓，无远程流水线 |
| `delivery.deploy_target` | 按 type 推荐 | none | 本地打包安装，不走上架/云端 |
| `quality.format/lint` | 按语言推荐 | none | 工具未安装，不生成不可执行的门 |

## Agent 记忆工程框架调研（2026-12-18）

本文回答「当前成熟 Agent 记忆框架在工程上怎么实现、对我方基于 agent-gateway 的记忆神经网 v6 有什么可借鉴」。资料来自用户提供的知乎回答全文、各项目 GitHub README 与目录（2026-12-18 实抓）。本文只记录调研结论，未改代码，后续推进需另行确认优先级与发起计划。

### 框架实现对照

| 项目 | 核心机制 | 仓库形态 | 采纳结论 |
| --- | --- | --- | --- |
| Mem0 | user/session/agent 三级作用域；2026-04 新算法改为一次性 ADD-only 抽取、entity linking、semantic + BM25 + entity 多信号检索 | `mem0/memory/main.py` 单 `Memory` 类加向量库/图库/LLM/embedder 适配器；我方已依赖 `mem0ai>=2.2,<3.0` | 已在用，参考多信号融合与开源评测基准 |
| Graphiti / Zep | 时序知识图谱：事实带 valid_at/invalid_at 有效期，可回溯 episode 原始数据，混合检索可挂 cross_encoder | `graphiti_core/` 分 nodes/edges/episodes/driver/search；`add_episode` 用 LLM 抽取、去重、失效旧边 | 借鉴事实有效期与历史 as-of 查询 |
| Letta（原 MemGPT） | OS 分层内存：core / recall / archival，Agent 用工具自改 core memory | 现源码为 `letta-ai/letta-code`（TS harness），原 Python 服务器在 archive 分支 | 借鉴常驻核心画像块 |
| A-MEM | Zettelkasten 笔记网络，写入时自动链接并演化旧笔记 | 论文级 Python 实现，工程化弱 | 不采纳 |
| MemOS | MemCube 三态：KV-cache / 文本 / LoRA 参数记忆统一调度 | 研究阶段 | 不采纳 |
| Fabulabot | State 状态机（`state_ops` + `expected_state_version` 乐观锁、409 冲突）、Append-only Events（`external_event_id` 幂等）、Memory 强制 `evidence_excerpt`、5 个 Streamable HTTP MCP 工具 | 公开仓库 `Fabulabot/Fabulabot` 仅含白皮书、MCP 规范与 payload 示例，服务端闭源 | 借鉴任务状态版本锁与写入证据门禁，不引入云端服务 |
| opencode | 本地 SQLite 会话持久化 + 上下文自动压缩 + `AGENTS.md` 规则注入 | 客户端自身实现，不是独立框架 | 无需采纳 |

### 与我方现状的差距

我方能力集中在 agent-gateway 的 `services/memory/`（架构见 [memory-brain.md](../.claude/docs/architecture/memory-brain.md)）：`memory_nodes` hot/cold → 神经元分组 → 每日建边（余弦门槛 0.62 + LLM 复核 + 桥接）→ CSR `GraphIndex` 扩散；FSRS-lite 遗忘与日重放；v6 锚点/实体别名/事实边（`category`/`slot`/`polarity`/`confidence`）与实体归并审计；recall 词面兜底 + 语义臂 + reranker + 锚点预算注入；热层使用 `mem0ai` + Qdrant。

真实缺口不在记忆结构，而在跨会话/跨工具的「当前生效状态」与写入门禁：

- 进度依赖 `.agent/status.md` 等文件与记忆自维护，多窗口或多 Agent 并发写没有版本校验，可能静默覆盖。
- `remember` 不强制证据；仅事实边有 `metadata.evidence` 幂等与 recall 注入过滤。
- 缺统一的任务事件时间线，复杂接力只能靠可改写的状态文件。

### 可推进事项（归属 agent-gateway 仓）

- 任务/工作流状态版本锁：显式操作加 `expected_version` 校验，冲突拒绝并要求重读，覆盖 Agent Mesh 多 Agent 并发场景。优先级最高。
- 写入证据门禁：决策与验证类 `remember` 要求 `source_files` 或证据摘录，延续事实边的证据幂等机制。
- 常驻核心画像块：评估高置信 personal 事实常驻提示块与当前 recall 预算注入的取舍。
- 事实有效期与历史查询：单值 slot 关闭旧边时保留有效期窗口，支持按时间点查询，需 v7 迁移与备份方案。
- 标准化评测：接入 LongMemEval / LoCoMo / BEAM 公开基准切片，补齐关联臂 before/after 对比。
- 三级紧凑检索：工作区/工作流级先紧凑搜索再精查，降低多工作区场景 token 消耗。

### 明确不采纳

- Letta 的 OS 分页式三层内存：现有 hot/cold + 神经元已覆盖。
- MemOS 参数记忆（LoRA）：本地桌面单用户场景不适用。
- Fabulabot 云托管、OAuth 2.1、多租户隔离：本地单机数据不外发，且本仓禁止新增服务端；其服务端亦闭源。
- opencode 的会话压缩与 SQLite 会话持久化：属客户端能力，不在我方职责内。

### 参考

- [知乎问题：关于 Agent 的记忆问题，目前有哪些成熟的工程落地框架？](https://www.zhihu.com/question/2046338534554989914/answer/2117025166358229476)
- [Fabulabot 公开仓库](https://github.com/Fabulabot/Fabulabot)
- [Mem0](https://github.com/mem0ai/mem0)
- [Graphiti](https://github.com/getzep/graphiti)
- [Letta](https://github.com/letta-ai/letta)
